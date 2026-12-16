#import <Foundation/Foundation.h>
#import "SensorMonitor.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, FanControlMode) {
    FanControlModeAuto = 0,
    FanControlModeFixed = 1,
    FanControlModeSensorBased = 2
};

extern NSString * const FanlineFanControllerDidUpdateNotification;
extern NSString * const FanlineThermalProtectionTriggeredNotification;

@interface FanConfig : NSObject
@property (nonatomic, assign) NSInteger fanIndex;
@property (nonatomic, assign) FanControlMode mode;
@property (nonatomic, assign) double fixedRPM;
@property (nonatomic, copy) NSString *sensorKey;
@property (nonatomic, assign) double startTempCelsius;
@property (nonatomic, assign) double maxTempCelsius;
- (NSDictionary *)toDictionary;
+ (instancetype)fromDictionary:(NSDictionary *)dict fanIndex:(NSInteger)index;
@end

@interface FanController : NSObject

@property (nonatomic, copy, readonly, nullable) NSString *conflictingAppName;
@property (nonatomic, assign, readonly) BOOL thermalProtectionTriggered;

+ (instancetype)sharedController;

- (void)start;
- (void)stop;

- (FanConfig *)configForFanIndex:(NSInteger)index defaultMinRPM:(double)minRPM maxRPM:(double)maxRPM;
- (void)setConfig:(FanConfig *)config;
- (void)resetAllToAuto;

/// Exposed for unit testing: returns YES if thermal protection (>= 100°C) tripped and reset fans to Auto.
- (BOOL)evaluateThermalProtectionWithCPUMax:(double)cpuMaxCelsius;

@end

NS_ASSUME_NONNULL_END
