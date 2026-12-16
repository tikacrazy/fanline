#import "Prefs.h"

NSString * const FanlineCheckForUpdatesKey  = @"FanlineCheckForUpdates";
NSString * const FanlineUseFahrenheitKey    = @"FanlineUseFahrenheit";
NSString * const FanlineMenuDisplayStyleKey = @"FanlineMenuDisplayStyle";
extern NSString * const FanlineMenuSensorKey;
NSString * const FanlineMenuSensorKey       = @"FanlineMenuSensorKey";
NSString * const FanlineOrangeThresholdKey  = @"FanlineOrangeThreshold";
NSString * const FanlineRedThresholdKey     = @"FanlineRedThreshold";
NSString * const FanlinePollIntervalKey     = @"FanlinePollInterval";
NSString * const FanlineFanConfigsKey       = @"FanlineFanConfigs";
NSString * const FanlinePrefsDidChangeNotification = @"FanlinePrefsDidChangeNotification";

@implementation FanlinePrefs

+ (void)registerDefaults {
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{
        FanlineCheckForUpdatesKey: @YES,
        FanlineUseFahrenheitKey: @NO,
        FanlineMenuDisplayStyleKey: @(FanlineMenuDisplayStyleTempOnly),
        FanlineMenuSensorKey: @"power_manager_die_average",
        FanlineOrangeThresholdKey: @85.0,
        FanlineRedThresholdKey: @95.0,
        FanlinePollIntervalKey: @2.0
    }];
}

+ (BOOL)useFahrenheit {
    return [[NSUserDefaults standardUserDefaults] boolForKey:FanlineUseFahrenheitKey];
}

+ (FanlineMenuDisplayStyle)menuDisplayStyle {
    NSInteger v = [[NSUserDefaults standardUserDefaults] integerForKey:FanlineMenuDisplayStyleKey];
    if (v < 0 || v > 2) return FanlineMenuDisplayStyleTempOnly;
    return (FanlineMenuDisplayStyle)v;
}

+ (NSString *)menuSensorKey {
    NSString *k = [[NSUserDefaults standardUserDefaults] stringForKey:FanlineMenuSensorKey];
    return (k.length > 0) ? k : @"power_manager_die_average";
}

+ (double)orangeThresholdCelsius {
    double v = [[NSUserDefaults standardUserDefaults] doubleForKey:FanlineOrangeThresholdKey];
    return (v >= 40.0 && v <= 115.0) ? v : 85.0;
}

+ (double)redThresholdCelsius {
    double v = [[NSUserDefaults standardUserDefaults] doubleForKey:FanlineRedThresholdKey];
    return (v >= 45.0 && v <= 120.0) ? v : 95.0;
}

+ (NSTimeInterval)pollIntervalSeconds {
    double v = [[NSUserDefaults standardUserDefaults] doubleForKey:FanlinePollIntervalKey];
    if (v <= 1.0) return 1.0;
    if (v >= 5.0) return 5.0;
    return 2.0;
}

+ (NSString *)formatTemp:(double)celsius {
    if ([self useFahrenheit]) {
        double f = celsius * 9.0 / 5.0 + 32.0;
        return [NSString stringWithFormat:@"%.0f°F", f];
    }
    return [NSString stringWithFormat:@"%.0f°C", celsius];
}

+ (NSString *)formatTempShort:(double)celsius {
    if ([self useFahrenheit]) {
        double f = celsius * 9.0 / 5.0 + 32.0;
        return [NSString stringWithFormat:@"%.0f°", f];
    }
    return [NSString stringWithFormat:@"%.0f°", celsius];
}

+ (NSString *)formatRPM:(double)rpm {
    static NSNumberFormatter *fmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fmt = [[NSNumberFormatter alloc] init];
        fmt.numberStyle = NSNumberFormatterDecimalStyle;
        fmt.maximumFractionDigits = 0;
    });
    return [fmt stringFromNumber:@(llround(rpm))] ?: [NSString stringWithFormat:@"%.0f", rpm];
}

@end
