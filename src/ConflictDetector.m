#import "ConflictDetector.h"
#import <AppKit/AppKit.h>

@implementation ConflictDetector

+ (nullable NSString *)detectConflictingFanApp {
    NSArray<NSRunningApplication *> *apps = [[NSWorkspace sharedWorkspace] runningApplications];
    for (NSRunningApplication *app in apps) {
        NSString *bid = app.bundleIdentifier.lowercaseString;
        if (!bid) continue;

        if ([bid isEqualToString:@"com.crystalidea.macsfancontrol"]) {
            return @"Macs Fan Control";
        }
        if ([bid isEqualToString:@"com.tunabellysoftware.tgpro"]) {
            return @"TG Pro";
        }
        if ([bid hasPrefix:@"com.eidac.smcfancontrol"]) {
            return @"smcFanControl";
        }
        if ([bid isEqualToString:@"eu.exelban.stats"]) {
            // Check if Stats has fan control enabled in its preferences.
            NSUserDefaults *statsDefaults = [[NSUserDefaults alloc] initWithSuiteName:@"eu.exelban.Stats"];
            id fanControl = [statsDefaults objectForKey:@"Fans_control"];
            if ([fanControl respondsToSelector:@selector(boolValue)] && [fanControl boolValue]) {
                return @"Stats";
            }
        }
    }
    return nil;
}

@end
