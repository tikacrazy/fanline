#import <Foundation/Foundation.h>
#import "SMC.h"
#import "HIDSensors.h"
#import "SensorCatalog.h"

NS_ASSUME_NONNULL_BEGIN

extern NSString * const FanlineSensorsDidUpdateNotification;

@interface SensorSnapshot : NSObject
@property (nonatomic, strong) NSArray<SMCFanInfo *> *fans;
@property (nonatomic, strong) NSArray<SensorEntry *> *sensors;
@property (nonatomic, strong) NSArray<SensorGroupSummary *> *groups;
@property (nonatomic, strong, nullable) NSNumber *cpuAverageCelsius;
@property (nonatomic, strong, nullable) NSNumber *cpuMaxCelsius;
- (nullable SensorEntry *)sensorForRawKey:(NSString *)rawKey;
@end

@interface SensorMonitor : NSObject

@property (nonatomic, strong, readonly, nullable) SensorSnapshot *latestSnapshot;
@property (nonatomic, assign) BOOL fullScanEnabled;

+ (instancetype)sharedMonitor;
- (void)start;
- (void)stop;
- (void)refreshNow;

@end

NS_ASSUME_NONNULL_END
