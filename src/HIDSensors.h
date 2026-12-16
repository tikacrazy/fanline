#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface HIDSensorReading : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) double temperature;
@end

@interface HIDSensors : NSObject

+ (NSArray<HIDSensorReading *> *)readTemperatureSensors;
+ (NSArray<HIDSensorReading *> *)readTemperatureSensorsMatchingNames:(nullable NSSet<NSString *> *)names
                                                  includeCPUSensors:(BOOL)includeCPUSensors;

@end

NS_ASSUME_NONNULL_END
