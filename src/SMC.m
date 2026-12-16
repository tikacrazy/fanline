#import "SMC.h"
#import <IOKit/IOKitLib.h>
#include <math.h>
#include <string.h>

enum {
    kSMCKernelIndex      = 2,
    kSMCCmdReadBytes     = 5,
    kSMCCmdWriteBytes    = 6,
    kSMCCmdGetKeyFromIdx = 8,
    kSMCCmdGetKeyInfo    = 9,
};

typedef struct {
    uint8_t  major;
    uint8_t  minor;
    uint8_t  build;
    uint8_t  reserved;
    uint16_t release;
} SMCVersion;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCPLimitData;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t  dataAttributes;
} SMCKeyInfoData;

typedef struct {
    uint32_t       key;
    SMCVersion     vers;
    SMCPLimitData  pLimitData;
    SMCKeyInfoData keyInfo;
    uint8_t        result;
    uint8_t        status;
    uint8_t        data8;
    uint32_t       data32;
    uint8_t        bytes[32];
} SMCKeyData_t;

_Static_assert(sizeof(SMCKeyData_t) == 80, "SMCKeyData_t must be 80 bytes");

BOOL SMCDecodeValue(const uint8_t *bytes, uint32_t dataSize, uint32_t dataType, double *outValue) {
    if (!bytes || !outValue || dataSize == 0) return NO;

    char typeStr[5];
    SMCStringFromFourCC(dataType, typeStr);

    if (strcmp(typeStr, "flt ") == 0 && dataSize == 4) {
        float f = 0.0f;
        memcpy(&f, bytes, sizeof(float));
        if (!isfinite(f)) return NO;
        *outValue = (double)f;
        return YES;
    }
    if (strcmp(typeStr, "fpe2") == 0 && dataSize == 2) {
        uint16_t raw = ((uint16_t)bytes[0] << 8) | (uint16_t)bytes[1];
        *outValue = (double)raw / 4.0;
        return YES;
    }
    if (strcmp(typeStr, "sp78") == 0 && dataSize == 2) {
        int16_t raw = (int16_t)(((uint16_t)bytes[0] << 8) | (uint16_t)bytes[1]);
        *outValue = (double)raw / 256.0;
        return YES;
    }
    if (strcmp(typeStr, "ui8 ") == 0 && dataSize == 1) {
        *outValue = (double)bytes[0];
        return YES;
    }
    if (strcmp(typeStr, "ui16") == 0 && dataSize == 2) {
        uint16_t raw = ((uint16_t)bytes[0] << 8) | (uint16_t)bytes[1];
        *outValue = (double)raw;
        return YES;
    }
    if (strcmp(typeStr, "ui32") == 0 && dataSize == 4) {
        uint32_t raw = ((uint32_t)bytes[0] << 24) |
                       ((uint32_t)bytes[1] << 16) |
                       ((uint32_t)bytes[2] << 8)  |
                       (uint32_t)bytes[3];
        *outValue = (double)raw;
        return YES;
    }
    if (strcmp(typeStr, "si8 ") == 0 && dataSize == 1) {
        int8_t raw = (int8_t)bytes[0];
        *outValue = (double)raw;
        return YES;
    }
    if (strcmp(typeStr, "si16") == 0 && dataSize == 2) {
        int16_t raw = (int16_t)(((uint16_t)bytes[0] << 8) | (uint16_t)bytes[1]);
        *outValue = (double)raw;
        return YES;
    }

    return NO;
}

BOOL SMCEncodeValue(double value, uint32_t dataType, uint32_t dataSize, uint8_t *outBytes) {
    if (!outBytes || dataSize == 0 || !isfinite(value)) return NO;

    char typeStr[5];
    SMCStringFromFourCC(dataType, typeStr);
    memset(outBytes, 0, dataSize);

    if (strcmp(typeStr, "flt ") == 0 && dataSize == 4) {
        float f = (float)value;
        memcpy(outBytes, &f, sizeof(float));
        return YES;
    }
    if (strcmp(typeStr, "fpe2") == 0 && dataSize == 2) {
        double clamped = value < 0 ? 0 : (value > 16383.75 ? 16383.75 : value);
        uint16_t raw = (uint16_t)llround(clamped * 4.0);
        outBytes[0] = (uint8_t)((raw >> 8) & 0xFF);
        outBytes[1] = (uint8_t)(raw & 0xFF);
        return YES;
    }
    if (strcmp(typeStr, "ui8 ") == 0 && dataSize == 1) {
        double clamped = value < 0 ? 0 : (value > 255.0 ? 255.0 : value);
        outBytes[0] = (uint8_t)llround(clamped);
        return YES;
    }
    if (strcmp(typeStr, "ui16") == 0 && dataSize == 2) {
        double clamped = value < 0 ? 0 : (value > 65535.0 ? 65535.0 : value);
        uint16_t raw = (uint16_t)llround(clamped);
        outBytes[0] = (uint8_t)((raw >> 8) & 0xFF);
        outBytes[1] = (uint8_t)(raw & 0xFF);
        return YES;
    }
    return NO;
}

@implementation SMCReading
@end

@implementation SMCFanInfo
@end

@interface SMCCachedKeyInfo : NSObject
@property (nonatomic, assign) uint32_t dataSize;
@property (nonatomic, assign) uint32_t dataType;
@end

@implementation SMCCachedKeyInfo
@end

@implementation SMCConnection {
    io_connect_t _conn;
    NSMutableDictionary<NSString *, SMCCachedKeyInfo *> *_keyInfoCache;
    NSArray<NSString *> *_cachedTempKeys;
    NSInteger _cachedFanCount;
    NSMutableDictionary<NSNumber *, NSString *> *_cachedFanNames;
    NSMutableDictionary<NSNumber *, NSNumber *> *_cachedFanMin;
    NSMutableDictionary<NSNumber *, NSNumber *> *_cachedFanMax;
    NSLock *_lock;
}

+ (nullable instancetype)open {
    CFMutableDictionaryRef matching = IOServiceMatching("AppleSMC");
    if (!matching) return nil;

    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, matching);
    if (!service) return nil;

    io_connect_t conn = 0;
    kern_return_t kr = IOServiceOpen(service, mach_task_self(), 0, &conn);
    IOObjectRelease(service);
    if (kr != kIOReturnSuccess || !conn) return nil;

    SMCConnection *instance = [[SMCConnection alloc] initWithConnection:conn];
    return instance;
}

- (instancetype)initWithConnection:(io_connect_t)conn {
    self = [super init];
    if (self) {
        _conn = conn;
        _keyInfoCache = [NSMutableDictionary dictionary];
        _cachedFanCount = -1;
        _cachedFanNames = [NSMutableDictionary dictionary];
        _cachedFanMin = [NSMutableDictionary dictionary];
        _cachedFanMax = [NSMutableDictionary dictionary];
        _lock = [[NSLock alloc] init];
    }
    return self;
}

- (void)dealloc {
    [self close];
}

- (void)close {
    [_lock lock];
    if (_conn) {
        IOServiceClose(_conn);
        _conn = 0;
    }
    [_lock unlock];
}

- (BOOL)callSMC:(uint8_t)selector input:(SMCKeyData_t *)inData output:(SMCKeyData_t *)outData {
    if (!_conn) return NO;
    size_t inSize = sizeof(SMCKeyData_t);
    size_t outSize = sizeof(SMCKeyData_t);
    inData->data8 = selector;
    kern_return_t kr = IOConnectCallStructMethod(_conn, kSMCKernelIndex, inData, inSize, outData, &outSize);
    return (kr == kIOReturnSuccess && outData->result == 0);
}

- (nullable SMCCachedKeyInfo *)keyInfoForKey:(NSString *)key {
    if (key.length != 4) return nil;
    SMCCachedKeyInfo *cached = _keyInfoCache[key];
    if (cached) return cached;

    const char *cKey = [key UTF8String];
    if (!cKey || strlen(cKey) != 4) return nil;

    SMCKeyData_t inData;
    SMCKeyData_t outData;
    memset(&inData, 0, sizeof(inData));
    memset(&outData, 0, sizeof(outData));
    inData.key = SMCFourCCFromString(cKey);

    if (![self callSMC:kSMCCmdGetKeyInfo input:&inData output:&outData]) {
        return nil;
    }
    if (outData.keyInfo.dataSize == 0 || outData.keyInfo.dataSize > 32) {
        return nil;
    }

    SMCCachedKeyInfo *info = [[SMCCachedKeyInfo alloc] init];
    info.dataSize = outData.keyInfo.dataSize;
    info.dataType = outData.keyInfo.dataType;
    _keyInfoCache[key] = info;
    return info;
}

- (BOOL)readRawForKey:(NSString *)key bytes:(uint8_t *)outBytes size:(uint32_t *)outSize type:(uint32_t *)outType {
    if (!key || !outBytes || !outSize || !outType) return NO;

    [_lock lock];
    SMCCachedKeyInfo *info = [self keyInfoForKey:key];
    if (!info) {
        [_lock unlock];
        return NO;
    }

    SMCKeyData_t inData;
    SMCKeyData_t outData;
    memset(&inData, 0, sizeof(inData));
    memset(&outData, 0, sizeof(outData));
    inData.key = SMCFourCCFromString([key UTF8String]);
    inData.keyInfo.dataSize = info.dataSize;

    BOOL ok = [self callSMC:kSMCCmdReadBytes input:&inData output:&outData];
    if (ok) {
        memcpy(outBytes, outData.bytes, info.dataSize);
        *outSize = info.dataSize;
        *outType = info.dataType;
    }
    [_lock unlock];
    return ok;
}

- (BOOL)readDoubleForKey:(NSString *)key value:(double *)outValue {
    if (!outValue) return NO;
    uint8_t bytes[32] = {0};
    uint32_t size = 0;
    uint32_t type = 0;
    if (![self readRawForKey:key bytes:bytes size:&size type:&type]) {
        return NO;
    }
    return SMCDecodeValue(bytes, size, type, outValue);
}

- (nullable NSString *)readStringForKey:(NSString *)key {
    uint8_t bytes[32] = {0};
    uint32_t size = 0;
    uint32_t type = 0;
    if (![self readRawForKey:key bytes:bytes size:&size type:&type]) {
        return nil;
    }
    // Trim trailing spaces and NULs
    NSInteger len = (NSInteger)size;
    while (len > 0 && (bytes[len - 1] == 0 || bytes[len - 1] == ' ')) {
        len--;
    }
    if (len <= 0) return nil;
    return [[NSString alloc] initWithBytes:bytes length:(NSUInteger)len encoding:NSUTF8StringEncoding];
}

- (NSInteger)fanCount {
    if (_cachedFanCount >= 0) return _cachedFanCount;
    double val = 0;
    if (![self readDoubleForKey:@"FNum" value:&val]) return 0;
    if (val < 0 || val > 16) return 0;
    _cachedFanCount = (NSInteger)llround(val);
    return _cachedFanCount;
}

- (NSArray<SMCFanInfo *> *)readFans {
    NSInteger count = [self fanCount];
    if (count <= 0) return @[];

    NSMutableArray<SMCFanInfo *> *fans = [NSMutableArray arrayWithCapacity:(NSUInteger)count];
    for (NSInteger i = 0; i < count; i++) {
        SMCFanInfo *fan = [[SMCFanInfo alloc] init];
        fan.index = i;
        NSNumber *idxKey = @(i);

        NSString *name = _cachedFanNames[idxKey];
        if (!name) {
            NSString *idKey = [NSString stringWithFormat:@"F%ldID", (long)i];
            NSString *rawName = [self readStringForKey:idKey];
            name = (rawName.length > 0) ? rawName : [NSString stringWithFormat:@"Fan %ld", (long)(i + 1)];
            _cachedFanNames[idxKey] = name;
        }
        fan.name = name;

        double v = 0;
        if ([self readDoubleForKey:[NSString stringWithFormat:@"F%ldAc", (long)i] value:&v]) fan.actualRPM = v;

        if (_cachedFanMin[idxKey]) {
            fan.minRPM = _cachedFanMin[idxKey].doubleValue;
        } else if ([self readDoubleForKey:[NSString stringWithFormat:@"F%ldMn", (long)i] value:&v]) {
            fan.minRPM = v;
            _cachedFanMin[idxKey] = @(v);
        }

        if (_cachedFanMax[idxKey]) {
            fan.maxRPM = _cachedFanMax[idxKey].doubleValue;
        } else if ([self readDoubleForKey:[NSString stringWithFormat:@"F%ldMx", (long)i] value:&v]) {
            fan.maxRPM = v;
            _cachedFanMax[idxKey] = @(v);
        }

        if ([self readDoubleForKey:[NSString stringWithFormat:@"F%ldTg", (long)i] value:&v]) fan.targetRPM = v;
        if ([self readDoubleForKey:[NSString stringWithFormat:@"F%ldMd", (long)i] value:&v]) fan.isManual = (v >= 0.5);

        [fans addObject:fan];
    }
    return fans;
}

- (NSArray<NSString *> *)discoverTemperatureKeys {
    [_lock lock];
    if (_cachedTempKeys) {
        NSArray<NSString *> *res = _cachedTempKeys;
        [_lock unlock];
        return res;
    }

    NSMutableArray<NSString *> *tempKeys = [NSMutableArray array];
    uint8_t countBytes[32] = {0};
    uint32_t countSize = 0;
    uint32_t countType = 0;
    [_lock unlock];

    double keyCountD = 0;
    if (![self readDoubleForKey:@"#KEY" value:&keyCountD] || keyCountD <= 0 || keyCountD > 4096) {
        [_lock lock];
        _cachedTempKeys = @[];
        [_lock unlock];
        return @[];
    }
    (void)countBytes; (void)countSize; (void)countType;

    uint32_t totalKeys = (uint32_t)keyCountD;
    [_lock lock];
    for (uint32_t i = 0; i < totalKeys; i++) {
        SMCKeyData_t inData;
        SMCKeyData_t outData;
        memset(&inData, 0, sizeof(inData));
        memset(&outData, 0, sizeof(outData));
        inData.data32 = i;
        if ([self callSMC:kSMCCmdGetKeyFromIdx input:&inData output:&outData]) {
            char keyStr[5];
            SMCStringFromFourCC(outData.key, keyStr);
            if (keyStr[0] == 'T') {
                [tempKeys addObject:[NSString stringWithUTF8String:keyStr]];
            }
        }
    }
    _cachedTempKeys = [tempKeys copy];
    NSArray<NSString *> *res = _cachedTempKeys;
    [_lock unlock];
    return res;
}

- (NSArray<SMCReading *> *)readTemperatureSensors {
    return [self readTemperatureSensorsForKeys:nil];
}

- (NSArray<SMCReading *> *)readTemperatureSensorsForKeys:(nullable NSSet<NSString *> *)filterKeys {
    NSArray<NSString *> *keys = filterKeys ? filterKeys.allObjects : [self discoverTemperatureKeys];
    if (keys.count == 0) return @[];

    NSMutableArray<SMCReading *> *readings = [NSMutableArray array];
    for (NSString *key in keys) {
        if (key.length != 4) continue;
        double val = 0;
        if ([self readDoubleForKey:key value:&val]) {
            if (isfinite(val) && val > 1.0 && val < 150.0) {
                SMCReading *r = [[SMCReading alloc] init];
                r.key = key;
                r.value = val;
                [readings addObject:r];
            }
        }
    }
    return readings;
}

#ifdef FANLINE_ENABLE_SMC_WRITE
- (BOOL)writeBytes:(const uint8_t *)bytes size:(uint32_t)size forKey:(NSString *)key {
    if (!bytes || size == 0 || size > 32 || key.length != 4) return NO;

    [_lock lock];
    SMCCachedKeyInfo *info = [self keyInfoForKey:key];
    if (!info || info.dataSize != size) {
        [_lock unlock];
        return NO;
    }

    SMCKeyData_t inData;
    SMCKeyData_t outData;
    memset(&inData, 0, sizeof(inData));
    memset(&outData, 0, sizeof(outData));
    inData.key = SMCFourCCFromString([key UTF8String]);
    inData.keyInfo.dataSize = info.dataSize;
    memcpy(inData.bytes, bytes, size);

    BOOL ok = [self callSMC:kSMCCmdWriteBytes input:&inData output:&outData];
    [_lock unlock];
    return ok;
}

- (BOOL)writeDouble:(double)value forKey:(NSString *)key {
    if (key.length != 4) return NO;

    [_lock lock];
    SMCCachedKeyInfo *info = [self keyInfoForKey:key];
    [_lock unlock];
    if (!info) return NO;

    uint8_t bytes[32] = {0};
    if (!SMCEncodeValue(value, info.dataType, info.dataSize, bytes)) {
        return NO;
    }
    return [self writeBytes:bytes size:info.dataSize forKey:key];
}
#endif

@end
