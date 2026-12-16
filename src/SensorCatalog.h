#import <Foundation/Foundation.h>
#import "SMC.h"
#import "HIDSensors.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SensorGroup) {
    SensorGroupCPU = 0,
    SensorGroupGPU,
    SensorGroupMemory,
    SensorGroupSSD,
    SensorGroupBattery,
    SensorGroupPower,
    SensorGroupAirflow,
    SensorGroupOther
};

@interface SensorEntry : NSObject
@property (nonatomic, copy) NSString *rawKey;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, assign) SensorGroup group;
@property (nonatomic, assign) double celsius;
@property (nonatomic, assign) BOOL isAverage;
@end

@interface SensorGroupSummary : NSObject
@property (nonatomic, assign) SensorGroup group;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, assign) double representativeCelsius;
@property (nonatomic, assign) double maxCelsius;
@property (nonatomic, strong) NSArray<SensorEntry *> *sensors;
@end

@interface SensorCatalog : NSObject

+ (SensorGroup)groupForRawName:(NSString *)rawName;
+ (NSString *)friendlyNameForRawName:(NSString *)rawName;
+ (NSString *)titleForGroup:(SensorGroup)group;

+ (NSArray<SensorEntry *> *)catalogFromHID:(NSArray<HIDSensorReading *> *)hid
                                       SMC:(NSArray<SMCReading *> *)smc;

+ (NSArray<SensorGroupSummary *> *)groupedSummariesFromEntries:(NSArray<SensorEntry *> *)entries;

/// Returns the average CPU die temperature (power_manager_die_average or PMU tdie* / CPU core average).
+ (nullable NSNumber *)cpuAverageCelsiusFromEntries:(NSArray<SensorEntry *> *)entries;
+ (nullable NSNumber *)cpuMaxCelsiusFromEntries:(NSArray<SensorEntry *> *)entries;

/// Pure offset-adjusted smoothing between full CPU scans.
double FanlineComputeSmoothedAverage(double fullAvg, double repAvgBaseline, double repAvgNow);
double FanlineComputeSmoothedMax(double fullMax, double repMaxBaseline, double repMaxNow);

@end

NS_ASSUME_NONNULL_END
