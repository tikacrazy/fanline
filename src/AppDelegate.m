#import "AppDelegate.h"
#import "Localization.h"
#import "UpdateChecker.h"

@interface AppDelegate ()
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) UpdateChecker *updateChecker;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

    self.updateChecker = [[UpdateChecker alloc] initWithRepository:@"tikacrazy/fanline" defaultsPrefix:@"Fanline"];

    self.statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
    NSImage *img = [NSImage imageWithSystemSymbolName:@"fan" accessibilityDescription:@"Fanline"];
    if (!img) {
        img = [NSImage imageWithSystemSymbolName:@"thermometer.medium" accessibilityDescription:@"Fanline"];
    }
    if (img) {
        [img setTemplate:YES];
        self.statusItem.button.image = img;
    } else {
        self.statusItem.button.title = @"Fanline";
    }

    NSMenu *menu = [[NSMenu alloc] init];
    NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:L(@"Quit Fanline") action:@selector(terminate:) keyEquivalent:@"q"];
    [menu addItem:quitItem];
    self.statusItem.menu = menu;
}

@end
