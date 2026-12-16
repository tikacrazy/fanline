#import "HIDSensors.h"
#import <IOKit/hidsystem/IOHIDLib.h>
#include <dlfcn.h>
#include <math.h>

typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEvent *IOHIDEventRef;

typedef IOHIDEventSystemClientRef (*HIDCreateFunc)(CFAllocatorRef);
typedef void (*HIDSetMatchingFunc)(IOHIDEventSystemClientRef, CFDictionaryRef);
typedef CFArrayRef (*HIDCopyServicesFunc)(IOHIDEventSystemClientRef);
typedef CFTypeRef (*HIDServiceCopyPropFunc)(IOHIDServiceClientRef, CFStringRef);
typedef IOHIDEventRef (*HIDServiceCopyEventFunc)(IOHIDServiceClientRef, int64_t, int32_t, int64_t);
typedef double (*HIDEventGetFloatFunc)(IOHIDEventRef, int32_t);

@implementation HIDSensorReading
@end

@interface HIDSensorEntryRef : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) IOHIDServiceClientRef service;
@property (nonatomic, assign) BOOL isCPUSensor;
@end

@implementation HIDSensorEntryRef
@end

@implementation HIDSensors

+ (NSArray<HIDSensorReading *> *)readTemperatureSensors {
    return [self readTemperatureSensorsMatchingNames:nil includeCPUSensors:YES];
}

+ (NSArray<HIDSensorReading *> *)readTemperatureSensorsMatchingNames:(nullable NSSet<NSString *> *)names
                                                  includeCPUSensors:(BOOL)includeCPUSensors {
    static HIDCreateFunc fnCreate = NULL;
    static HIDSetMatchingFunc fnSetMatching = NULL;
    static HIDCopyServicesFunc fnCopyServices = NULL;
    static HIDServiceCopyPropFunc fnCopyProp = NULL;
    static HIDServiceCopyEventFunc fnCopyEvent = NULL;
    static HIDEventGetFloatFunc fnGetFloat = NULL;
    static IOHIDEventSystemClientRef sClient = NULL;
    static CFArrayRef sServices = NULL;
    static NSArray<HIDSensorEntryRef *> *sCachedEntries = nil;
    static NSArray<HIDSensorEntryRef *> *sCPUEntries = nil;
    static NSDictionary<NSString *, HIDSensorEntryRef *> *sByName = nil;
    static NSLock *sLock = nil;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sLock = [[NSLock alloc] init];
        fnCreate = (HIDCreateFunc)dlsym(RTLD_DEFAULT, "IOHIDEventSystemClientCreate");
        fnSetMatching = (HIDSetMatchingFunc)dlsym(RTLD_DEFAULT, "IOHIDEventSystemClientSetMatching");
        fnCopyServices = (HIDCopyServicesFunc)dlsym(RTLD_DEFAULT, "IOHIDEventSystemClientCopyServices");
        fnCopyProp = (HIDServiceCopyPropFunc)dlsym(RTLD_DEFAULT, "IOHIDServiceClientCopyProperty");
        fnCopyEvent = (HIDServiceCopyEventFunc)dlsym(RTLD_DEFAULT, "IOHIDServiceClientCopyEvent");
        fnGetFloat = (HIDEventGetFloatFunc)dlsym(RTLD_DEFAULT, "IOHIDEventGetFloatValue");

        if (fnCreate && fnSetMatching && fnCopyServices && fnCopyProp) {
            sClient = fnCreate(kCFAllocatorDefault);
            if (sClient) {
                NSDictionary *matching = @{
                    @"PrimaryUsagePage": @(0xff00),
                    @"PrimaryUsage": @(5)
                };
                fnSetMatching(sClient, (__bridge CFDictionaryRef)matching);
                sServices = fnCopyServices(sClient);
                if (sServices) {
                    NSMutableArray<HIDSensorEntryRef *> *list = [NSMutableArray array];
                    NSMutableArray<HIDSensorEntryRef *> *cpuList = [NSMutableArray array];
                    NSMutableDictionary<NSString *, HIDSensorEntryRef *> *byName = [NSMutableDictionary dictionary];
                    CFIndex count = CFArrayGetCount(sServices);
                    for (CFIndex i = 0; i < count; i++) {
                        IOHIDServiceClientRef svc = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(sServices, i);
                        if (!svc) continue;
                        CFTypeRef prop = fnCopyProp(svc, CFSTR("Product"));
                        NSString *name = nil;
                        if (prop && CFGetTypeID(prop) == CFStringGetTypeID()) {
                            name = [(__bridge NSString *)prop copy];
                        }
                        if (prop) CFRelease(prop);
                        if (name.length == 0) continue;

                        HIDSensorEntryRef *entry = [[HIDSensorEntryRef alloc] init];
                        entry.name = name;
                        entry.service = svc;
                        entry.isCPUSensor = ([name hasPrefix:@"PMU tdie"] ||
                                             [name hasPrefix:@"pACC"] ||
                                             [name hasPrefix:@"eACC"]);
                        [list addObject:entry];
                        if (!byName[name]) byName[name] = entry;
                        if (entry.isCPUSensor) [cpuList addObject:entry];
                    }
                    sCachedEntries = [list copy];
                    sCPUEntries = [cpuList copy];
                    sByName = [byName copy];
                }
            }
        }
    });

    if (!fnCopyEvent || !fnGetFloat || sCachedEntries.count == 0) {
        return @[];
    }

    NSArray<HIDSensorEntryRef *> *targets = nil;
    if (names == nil) {
        targets = sCachedEntries;
    } else {
        NSMutableArray<HIDSensorEntryRef *> *filtered = [NSMutableArray array];
        NSMutableSet<NSString *> *seen = [NSMutableSet set];
        if (includeCPUSensors) {
            for (HIDSensorEntryRef *e in sCPUEntries) {
                [filtered addObject:e];
                [seen addObject:e.name];
            }
        }
        for (NSString *n in names) {
            if ([seen containsObject:n]) continue;
            HIDSensorEntryRef *e = sByName[n];
            if (e) {
                [filtered addObject:e];
                [seen addObject:n];
            }
        }
        targets = filtered;
    }

    NSMutableArray<HIDSensorReading *> *results = [NSMutableArray arrayWithCapacity:targets.count];
    const int64_t kIOHIDEventTypeTemperature = 15;
    const int32_t kIOHIDEventFieldTemperatureLevel = (int32_t)(kIOHIDEventTypeTemperature << 16);

    [sLock lock];
    for (HIDSensorEntryRef *entry in targets) {
        IOHIDEventRef event = fnCopyEvent(entry.service, kIOHIDEventTypeTemperature, 0, 0);
        if (!event) continue;

        double temp = fnGetFloat(event, kIOHIDEventFieldTemperatureLevel);
        CFRelease(event);

        if (isfinite(temp) && temp > -20.0 && temp < 150.0) {
            HIDSensorReading *reading = [[HIDSensorReading alloc] init];
            reading.name = entry.name;
            reading.temperature = temp;
            [results addObject:reading];
        }
    }
    [sLock unlock];

    return results;
}

@end
