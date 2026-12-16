#import <Cocoa/Cocoa.h>

@interface SettingsWindowController : NSWindowController

+ (instancetype)sharedController;
- (void)showSettings;

@end
