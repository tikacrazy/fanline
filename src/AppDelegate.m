#import "AppDelegate.h"
#import "Prefs.h"
#import "SensorMonitor.h"
#import "FanController.h"
#import "HelperClient.h"
#import "StatusItemController.h"
#import "SettingsWindowController.h"
#import "UpdateChecker.h"

@interface AppDelegate ()
@property (nonatomic, strong) StatusItemController *statusController;
@property (nonatomic, strong) UpdateChecker *updateChecker;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    [FanlinePrefs registerDefaults];

    self.updateChecker = [[UpdateChecker alloc] initWithRepository:@"tikacrazy/fanline" defaultsPrefix:@"Fanline"];
    self.statusController = [[StatusItemController alloc] init];

    __weak typeof(self) weakSelf = self;
    self.statusController.onOpenSettings = ^{
        [[SettingsWindowController sharedController] showSettings];
    };
    self.statusController.onCheckForUpdates = ^{
        [weakSelf.updateChecker checkNow];
    };

    [HelperClient sharedClient];
    [[FanController sharedController] start];
    [[SensorMonitor sharedMonitor] start];

    if ([[NSUserDefaults standardUserDefaults] boolForKey:FanlineCheckForUpdatesKey]) {
        [self.updateChecker checkInBackgroundIfDue];
    }
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [[FanController sharedController] stop];
    [[SensorMonitor sharedMonitor] stop];
}

@end
