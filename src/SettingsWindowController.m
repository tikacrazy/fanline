#import "SettingsWindowController.h"
#import "SettingsKit.h"
#import "AppLanguage.h"
#import "Localization.h"
#import "Prefs.h"
#import "SensorMonitor.h"
#import "HelperClient.h"
#import "UpdateChecker.h"
#import <ServiceManagement/ServiceManagement.h>

@interface SettingsWindowController () <NSWindowDelegate>
@end

@implementation SettingsWindowController {
    NSSwitch *_launchAtLogin;
    NSSwitch *_checkUpdates;
    NSPopUpButton *_unitPopup;
    NSPopUpButton *_displayStylePopup;
    NSPopUpButton *_sensorPopup;
    NSPopUpButton *_orangeThresholdPopup;
    NSPopUpButton *_redThresholdPopup;
    NSPopUpButton *_pollIntervalPopup;
    NSTextField *_helperStatusLabel;
    NSButton *_helperActionButton;
}

+ (instancetype)sharedController {
    static SettingsWindowController *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        instance = [[SettingsWindowController alloc] init];
    });
    return instance;
}

- (instancetype)init {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 540, 560)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskFullSizeContentView
                                                     backing:NSBackingStoreBuffered
                                                       defer:YES];
    window.title = L(@"Fanline Settings");
    window.titlebarAppearsTransparent = YES;
    window.titleVisibility = NSWindowTitleHidden;
    window.movableByWindowBackground = YES;
    window.releasedWhenClosed = NO;

    self = [super initWithWindow:window];
    if (self) {
        window.delegate = self;
        [self registerFirstLaunchLoginItemIfNeeded];
        [self buildUI];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshHelperStatusUI)
                                                     name:FanlineHelperStatusDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)registerFirstLaunchLoginItemIfNeeded {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud boolForKey:@"FanlineDidSetupLoginItem"]) return;
    [ud setBool:YES forKey:@"FanlineDidSetupLoginItem"];
    if (@available(macOS 13.0, *)) {
        [[SMAppService mainAppService] registerAndReturnError:nil];
    }
}

- (NSTextField *)subtitleLabelIn:(NSView *)row {
    for (NSView *sub in row.subviews) {
        if ([sub isKindOfClass:[NSStackView class]]) {
            NSStackView *sv = (NSStackView *)sub;
            if (sv.arrangedSubviews.count > 1 && [sv.arrangedSubviews[1] isKindOfClass:[NSTextField class]]) {
                return (NSTextField *)sv.arrangedSubviews[1];
            }
        }
    }
    return nil;
}

- (void)buildUI {
    NSString *version = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0.0";
    _launchAtLogin = [SettingsKit switchWithTarget:self action:@selector(toggleLogin:)];
    _checkUpdates = [SettingsKit switchWithTarget:self action:@selector(toggleUpdates:)];
    NSButton *checkNow = [NSButton buttonWithTitle:L(@"Check Now") target:self action:@selector(checkNow:)];

    _unitPopup = [NSPopUpButton new];
    [_unitPopup addItemWithTitle:@"°C (Celsius)"];
    _unitPopup.lastItem.tag = 0;
    [_unitPopup addItemWithTitle:@"°F (Fahrenheit)"];
    _unitPopup.lastItem.tag = 1;
    _unitPopup.target = self;
    _unitPopup.action = @selector(chooseUnit:);

    _displayStylePopup = [NSPopUpButton new];
    [_displayStylePopup addItemWithTitle:L(@"Temperature only")];
    _displayStylePopup.lastItem.tag = FanlineMenuDisplayStyleTempOnly;
    [_displayStylePopup addItemWithTitle:L(@"Temperature and RPM")];
    _displayStylePopup.lastItem.tag = FanlineMenuDisplayStyleTempAndRPM;
    [_displayStylePopup addItemWithTitle:L(@"Two small lines")];
    _displayStylePopup.lastItem.tag = FanlineMenuDisplayStyleTwoLines;
    _displayStylePopup.target = self;
    _displayStylePopup.action = @selector(chooseDisplayStyle:);

    _sensorPopup = [NSPopUpButton new];
    _sensorPopup.target = self;
    _sensorPopup.action = @selector(chooseSensor:);

    _orangeThresholdPopup = [NSPopUpButton new];
    for (NSNumber *t in @[@75, @80, @85, @90]) {
        [_orangeThresholdPopup addItemWithTitle:[NSString stringWithFormat:@"%ld°C", (long)t.integerValue]];
        _orangeThresholdPopup.lastItem.tag = t.integerValue;
    }
    _orangeThresholdPopup.target = self;
    _orangeThresholdPopup.action = @selector(chooseOrangeThreshold:);

    _redThresholdPopup = [NSPopUpButton new];
    for (NSNumber *t in @[@85, @90, @95, @100]) {
        [_redThresholdPopup addItemWithTitle:[NSString stringWithFormat:@"%ld°C", (long)t.integerValue]];
        _redThresholdPopup.lastItem.tag = t.integerValue;
    }
    _redThresholdPopup.target = self;
    _redThresholdPopup.action = @selector(chooseRedThreshold:);

    _pollIntervalPopup = [NSPopUpButton new];
    for (NSNumber *sec in @[@1, @2, @5]) {
        [_pollIntervalPopup addItemWithTitle:[NSString stringWithFormat:L(@"Every %ld s"), (long)sec.integerValue]];
        _pollIntervalPopup.lastItem.tag = sec.integerValue;
    }
    _pollIntervalPopup.target = self;
    _pollIntervalPopup.action = @selector(choosePollInterval:);

    _helperActionButton = [NSButton buttonWithTitle:L(@"Install Fan Helper…") target:self action:@selector(helperAction:)];
    NSView *helperRow = [SettingsKit rowWithTitle:L(@"Fan driver status") subtitle:@" " control:_helperActionButton];
    _helperStatusLabel = [self subtitleLabelIn:helperRow];

    NSStackView *form = [SettingsKit formWithViews:@[
        [SettingsKit headerWithTitle:@"Fanline" subtitle:[NSString stringWithFormat:L(@"Version %@"), version]],

        [SettingsKit sectionTitle:L(@"General") symbol:@"gearshape.fill" color:[NSColor systemGrayColor]],
        [SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Launch at login") subtitle:nil control:_launchAtLogin],
            [SettingsKit rowWithTitle:L(@"Language") subtitle:L(@"Takes effect after restart") control:[AppLanguage popUpButton]],
            [SettingsKit rowWithTitle:L(@"Temperature unit") subtitle:nil control:_unitPopup],
            [SettingsKit rowWithTitle:L(@"Check for updates automatically") subtitle:nil control:_checkUpdates],
            [SettingsKit rowWithTitle:L(@"Updates") subtitle:nil control:checkNow]
        ]],

        [SettingsKit sectionTitle:L(@"Menu Bar") symbol:@"menubar.rectangle" color:[NSColor systemOrangeColor]],
        [SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Display style") subtitle:nil control:_displayStylePopup],
            [SettingsKit rowWithTitle:L(@"Displayed sensor") subtitle:nil control:_sensorPopup],
            [SettingsKit rowWithTitle:L(@"Orange warning threshold") subtitle:nil control:_orangeThresholdPopup],
            [SettingsKit rowWithTitle:L(@"Red warning threshold") subtitle:nil control:_redThresholdPopup]
        ]],

        [SettingsKit sectionTitle:L(@"Refresh") symbol:@"arrow.clockwise" color:[NSColor systemBlueColor]],
        [SettingsKit cardWithRows:@[
            [SettingsKit rowWithTitle:L(@"Update interval") subtitle:nil control:_pollIntervalPopup]
        ]],

        [SettingsKit sectionTitle:L(@"Fan Control") symbol:@"fan.fill" color:[NSColor systemRedColor]],
        [SettingsKit cardWithRows:@[
            helperRow,
            [SettingsKit noteRow:L(@"Administrator password is required only to install or remove the fan driver. Reading temperatures never requires a password.")]
        ]]
    ] width:540];

    [SettingsKit installForm:form inWindow:self.window];
}

- (void)showSettings {
    [SensorMonitor sharedMonitor].fullScanEnabled = YES;
    [self syncFromDefaults];
    [[HelperClient sharedClient] refreshStatusWithCompletion:nil];
    [self showWindow:nil];
    [self.window center];
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)windowWillClose:(NSNotification *)notification {
    [SensorMonitor sharedMonitor].fullScanEnabled = NO;
}

- (void)windowWillLoad {
    [super windowWillLoad];
}

- (void)syncFromDefaults {
    if (@available(macOS 13.0, *)) {
        _launchAtLogin.state = ([SMAppService mainAppService].status == SMAppServiceStatusEnabled) ? NSControlStateValueOn : NSControlStateValueOff;
    }
    _checkUpdates.state = [[NSUserDefaults standardUserDefaults] boolForKey:FanlineCheckForUpdatesKey] ? NSControlStateValueOn : NSControlStateValueOff;
    [_unitPopup selectItemWithTag:[FanlinePrefs useFahrenheit] ? 1 : 0];
    [_displayStylePopup selectItemWithTag:[FanlinePrefs menuDisplayStyle]];
    [_orangeThresholdPopup selectItemWithTag:(NSInteger)llround([FanlinePrefs orangeThresholdCelsius])];
    [_redThresholdPopup selectItemWithTag:(NSInteger)llround([FanlinePrefs redThresholdCelsius])];
    [_pollIntervalPopup selectItemWithTag:(NSInteger)llround([FanlinePrefs pollIntervalSeconds])];

    [_sensorPopup removeAllItems];
    NSString *currentKey = [FanlinePrefs menuSensorKey];
    SensorSnapshot *snap = [SensorMonitor sharedMonitor].latestSnapshot;
    NSMutableSet<NSString *> *added = [NSMutableSet set];

    NSMenuItem *avgItem = [[NSMenuItem alloc] initWithTitle:L(@"CPU Die Average") action:nil keyEquivalent:@""];
    avgItem.representedObject = @"power_manager_die_average";
    [_sensorPopup.menu addItem:avgItem];
    [added addObject:@"power_manager_die_average"];

    for (SensorEntry *e in snap.sensors) {
        if ([added containsObject:e.rawKey]) continue;
        if (e.group == SensorGroupCPU || e.group == SensorGroupGPU || e.group == SensorGroupSSD || e.group == SensorGroupBattery) {
            NSString *title = [e.displayName isEqualToString:e.rawKey]
                ? e.rawKey
                : [NSString stringWithFormat:@"%@ (%@)", e.displayName, e.rawKey];
            NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
            it.representedObject = e.rawKey;
            [_sensorPopup.menu addItem:it];
            [added addObject:e.rawKey];
        }
    }

    for (NSMenuItem *it in _sensorPopup.itemArray) {
        if ([it.representedObject isEqualToString:currentKey]) {
            [_sensorPopup selectItem:it];
            break;
        }
    }

    [self refreshHelperStatusUI];
}

- (void)refreshHelperStatusUI {
    FanlineHelperStatus st = [HelperClient sharedClient].status;
    switch (st) {
        case FanlineHelperStatusNotInstalled:
            _helperStatusLabel.stringValue = L(@"Not installed (read-only mode)");
            _helperStatusLabel.textColor = [NSColor secondaryLabelColor];
            _helperActionButton.title = L(@"Install Fan Helper…");
            break;
        case FanlineHelperStatusNeedsApproval:
            _helperStatusLabel.stringValue = L(@"Needs approval in Login Items");
            _helperStatusLabel.textColor = [NSColor systemOrangeColor];
            _helperActionButton.title = L(@"Install Fan Helper…");
            break;
        case FanlineHelperStatusNeedsUpdate:
            _helperStatusLabel.stringValue = L(@"Needs update");
            _helperStatusLabel.textColor = [NSColor systemOrangeColor];
            _helperActionButton.title = L(@"Update Fan Helper…");
            break;
        case FanlineHelperStatusRunning:
            _helperStatusLabel.stringValue = L(@"Running");
            _helperStatusLabel.textColor = [NSColor systemGreenColor];
            _helperActionButton.title = L(@"Uninstall Fan Helper…");
            break;
    }
}

#pragma mark - Actions

- (void)toggleLogin:(NSSwitch *)sender {
    if (@available(macOS 13.0, *)) {
        SMAppService *svc = [SMAppService mainAppService];
        if (sender.state == NSControlStateValueOn) {
            [svc registerAndReturnError:nil];
        } else {
            [svc unregisterAndReturnError:nil];
        }
    }
}

- (void)toggleUpdates:(NSSwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:(sender.state == NSControlStateValueOn) forKey:FanlineCheckForUpdatesKey];
}

- (void)checkNow:(id)sender {
    UpdateChecker *uc = [[UpdateChecker alloc] initWithRepository:@"tikacrazy/fanline" defaultsPrefix:@"Fanline"];
    [uc checkNow];
}

- (void)chooseUnit:(NSPopUpButton *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:(sender.selectedTag == 1) forKey:FanlineUseFahrenheitKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:FanlinePrefsDidChangeNotification object:nil];
}

- (void)chooseDisplayStyle:(NSPopUpButton *)sender {
    [[NSUserDefaults standardUserDefaults] setInteger:sender.selectedTag forKey:FanlineMenuDisplayStyleKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:FanlinePrefsDidChangeNotification object:nil];
}

- (void)chooseSensor:(NSPopUpButton *)sender {
    NSString *key = sender.selectedItem.representedObject;
    if (key) {
        [[NSUserDefaults standardUserDefaults] setObject:key forKey:FanlineMenuSensorKey];
        [[NSNotificationCenter defaultCenter] postNotificationName:FanlinePrefsDidChangeNotification object:nil];
    }
}

- (void)chooseOrangeThreshold:(NSPopUpButton *)sender {
    [[NSUserDefaults standardUserDefaults] setDouble:(double)sender.selectedTag forKey:FanlineOrangeThresholdKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:FanlinePrefsDidChangeNotification object:nil];
}

- (void)chooseRedThreshold:(NSPopUpButton *)sender {
    [[NSUserDefaults standardUserDefaults] setDouble:(double)sender.selectedTag forKey:FanlineRedThresholdKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:FanlinePrefsDidChangeNotification object:nil];
}

- (void)choosePollInterval:(NSPopUpButton *)sender {
    [[NSUserDefaults standardUserDefaults] setDouble:(double)sender.selectedTag forKey:FanlinePollIntervalKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:FanlinePrefsDidChangeNotification object:nil];
}

- (void)helperAction:(id)sender {
    FanlineHelperStatus st = [HelperClient sharedClient].status;
    _helperActionButton.enabled = NO;
    if (st == FanlineHelperStatusRunning) {
        [[HelperClient sharedClient] uninstallHelperWithCompletion:^(BOOL ok, NSString * _Nullable errorMessage) {
            self->_helperActionButton.enabled = YES;
            if (!ok && errorMessage) {
                NSAlert *a = [NSAlert new];
                a.messageText = L(@"Failed to remove fan helper");
                a.informativeText = errorMessage;
                [a runModal];
            }
            [self refreshHelperStatusUI];
        }];
    } else {
        [[HelperClient sharedClient] installHelperWithCompletion:^(BOOL ok, NSString * _Nullable errorMessage) {
            self->_helperActionButton.enabled = YES;
            if (!ok && errorMessage) {
                NSAlert *a = [NSAlert new];
                a.messageText = L(@"Failed to install fan helper");
                a.informativeText = errorMessage;
                [a runModal];
            }
            [self refreshHelperStatusUI];
        }];
    }
}

@end
