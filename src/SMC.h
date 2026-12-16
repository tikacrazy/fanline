#import <Foundation/Foundation.h>
#include <stdint.h>

NS_ASSUME_NONNULL_BEGIN

/// Four-character SMC key/type code helpers.
static inline uint32_t SMCFourCCFromString(const char *str) {
    if (!str || strlen(str) < 4) return 0;
    return ((uint32_t)(uint8_t)str[0] << 24) |
           ((uint32_t)(uint8_t)str[1] << 16) |
           ((uint32_t)(uint8_t)str[2] << 8)  |
           ((uint32_t)(uint8_t)str[3]);
}

static inline void SMCStringFromFourCC(uint32_t code, char out[_Nonnull 5]) {
    out[0] = (char)((code >> 24) & 0xFF);
    out[1] = (char)((code >> 16) & 0xFF);
    out[2] = (char)((code >> 8)  & 0xFF);
    out[3] = (char)(code & 0xFF);
    out[4] = '\0';
}

/// Decodes raw SMC bytes into a double. Returns YES if the type is supported.
BOOL SMCDecodeValue(const uint8_t *bytes, uint32_t dataSize, uint32_t dataType, double *outValue);

/// Encodes a double into raw SMC bytes for a given dataType/dataSize.
BOOL SMCEncodeValue(double value, uint32_t dataType, uint32_t dataSize, uint8_t *outBytes);

typedef struct {
    NSInteger index;
    double actualRPM;
    double minRPM;
    double maxRPM;
    double targetRPM;
    BOOL isManual;
} SMCFanReading;

@interface SMCReading : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, assign) double value;
@end

@interface SMCFanInfo : NSObject
@property (nonatomic, assign) NSInteger index;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) double actualRPM;
@property (nonatomic, assign) double minRPM;
@property (nonatomic, assign) double maxRPM;
@property (nonatomic, assign) double targetRPM;
@property (nonatomic, assign) BOOL isManual;
@end

@interface SMCConnection : NSObject

+ (nullable instancetype)open;
- (void)close;

- (BOOL)readDoubleForKey:(NSString *)key value:(double *)outValue;
- (BOOL)readRawForKey:(NSString *)key bytes:(uint8_t * _Nonnull)outBytes size:(uint32_t * _Nonnull)outSize type:(uint32_t * _Nonnull)outType;

- (NSInteger)fanCount;
- (NSArray<SMCFanInfo *> *)readFans;
- (NSArray<SMCReading *> *)readTemperatureSensors;
- (NSArray<SMCReading *> *)readTemperatureSensorsForKeys:(nullable NSSet<NSString *> *)keys;

#ifdef FANLINE_ENABLE_SMC_WRITE
- (BOOL)writeBytes:(const uint8_t *)bytes size:(uint32_t)size forKey:(NSString *)key;
- (BOOL)writeDouble:(double)value forKey:(NSString *)key;
#endif

@end

NS_ASSUME_NONNULL_END
