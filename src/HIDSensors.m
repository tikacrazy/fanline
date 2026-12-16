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

@implementation HIDSensors

+ (NSArray<HIDSensorReading *> *)readTemperatureSensors {
    static HIDCreateFunc fnCreate = NULL;
    static HIDSetMatchingFunc fnSetMatching = NULL;
    static HIDCopyServicesFunc fnCopyServices = NULL;
    static HIDServiceCopyPropFunc fnCopyProp = NULL;
    static HIDServiceCopyEventFunc fnCopyEvent = NULL;
    static HIDEventGetFloatFunc fnGetFloat = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fnCreate = (HIDCreateFunc)dlsym(RTLD_DEFAULT, "IOHIDEventSystemClientCreate");
        fnSetMatching = (HIDSetMatchingFunc)dlsym(RTLD_DEFAULT, "IOHIDEventSystemClientSetMatching");
        fnCopyServices = (HIDCopyServicesFunc)dlsym(RTLD_DEFAULT, "IOHIDEventSystemClientCopyServices");
        fnCopyProp = (HIDServiceCopyPropFunc)dlsym(RTLD_DEFAULT, "IOHIDServiceClientCopyProperty");
        fnCopyEvent = (HIDServiceCopyEventFunc)dlsym(RTLD_DEFAULT, "IOHIDServiceClientCopyEvent");
        fnGetFloat = (HIDEventGetFloatFunc)dlsym(RTLD_DEFAULT, "IOHIDEventGetFloatValue");
    });

    if (!fnCreate || !fnSetMatching || !fnCopyServices || !fnCopyProp || !fnCopyEvent || !fnGetFloat) {
        return @[];
    }

    IOHIDEventSystemClientRef client = fnCreate(kCFAllocatorDefault);
    if (!client) return @[];

    NSDictionary *matching = @{
        @"PrimaryUsagePage": @(0xff00),
        @"PrimaryUsage": @(5)
    };
    fnSetMatching(client, (__bridge CFDictionaryRef)matching);

    CFArrayRef services = fnCopyServices(client);
    if (!services) {
        CFRelease(client);
        return @[];
    }

    NSMutableArray<HIDSensorReading *> *results = [NSMutableArray array];
    CFIndex count = CFArrayGetCount(services);
    const int64_t kIOHIDEventTypeTemperature = 15;
    const int32_t kIOHIDEventFieldTemperatureLevel = (int32_t)(kIOHIDEventTypeTemperature << 16);

    for (CFIndex i = 0; i < count; i++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
        if (!service) continue;

        CFTypeRef prop = fnCopyProp(service, CFSTR("Product"));
        NSString *name = nil;
        if (prop && CFGetTypeID(prop) == CFStringGetTypeID()) {
            name = [(__bridge NSString *)prop copy];
        }
        if (prop) CFRelease(prop);
        if (name.length == 0) continue;

        IOHIDEventRef event = fnCopyEvent(service, kIOHIDEventTypeTemperature, 0, 0);
        if (!event) continue;

        double temp = fnGetFloat(event, kIOHIDEventFieldTemperatureLevel);
        CFRelease(event);

        if (isfinite(temp) && temp > -20.0 && temp < 150.0) {
            HIDSensorReading *reading = [[HIDSensorReading alloc] init];
            reading.name = name;
            reading.temperature = temp;
            [results addObject:reading];
        }
    }

    CFRelease(services);
    CFRelease(client);
    return results;
}

@end
