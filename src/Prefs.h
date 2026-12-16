#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, FanlineMenuDisplayStyle) {
    FanlineMenuDisplayStyleTempOnly = 0,
    FanlineMenuDisplayStyleTempAndRPM = 1,
    FanlineMenuDisplayStyleTwoLines = 2
};

extern NSString * const FanlineCheckForUpdatesKey;
extern NSString * const FanlineUseFahrenheitKey;
extern NSString * const FanlineMenuDisplayStyleKey;
extern NSString * const FanlineMenuSensorKey;
extern NSString * const FanlineOrangeThresholdKey;
extern NSString * const FanlineRedThresholdKey;
extern NSString * const FanlinePollIntervalKey;
extern NSString * const FanlineFanConfigsKey;
extern NSString * const FanlinePrefsDidChangeNotification;

@interface FanlinePrefs : NSObject

+ (void)registerDefaults;
+ (BOOL)useFahrenheit;
+ (FanlineMenuDisplayStyle)menuDisplayStyle;
+ (NSString *)menuSensorKey;
+ (double)orangeThresholdCelsius;
+ (double)redThresholdCelsius;
+ (NSTimeInterval)pollIntervalSeconds;

+ (NSString *)formatTemp:(double)celsius;
+ (NSString *)formatTempShort:(double)celsius;
+ (NSString *)formatRPM:(double)rpm;

@end

NS_ASSUME_NONNULL_END
