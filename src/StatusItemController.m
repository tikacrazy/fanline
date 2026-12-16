#import "StatusItemController.h"
#import "SensorMonitor.h"
#import "FanController.h"
#import "HelperClient.h"
#import "Prefs.h"
#import "Localization.h"
#include <math.h>

@interface FanlinePopoverViewController : NSViewController
@property (nonatomic, copy, nullable) void (^onOpenSettings)(void);
@property (nonatomic, copy, nullable) void (^onCheckForUpdates)(void);
- (void)updateWithSnapshot:(nullable SensorSnapshot *)snapshot;
@end

@implementation FanlinePopoverViewController {
    NSScrollView *_scrollView;
    NSStackView *_rootStack;
    NSMutableSet<NSNumber *> *_expandedGroups;
    SensorSnapshot *_lastSnapshot;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _expandedGroups = [NSMutableSet set];
    }
    return self;
}

- (void)loadView {
    NSView *container = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 330, 400)];
    self.view = container;

    _scrollView = [[NSScrollView alloc] initWithFrame:container.bounds];
    _scrollView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _scrollView.drawsBackground = NO;
    _scrollView.hasVerticalScroller = YES;
    _scrollView.autohidesScrollers = YES;
    [container addSubview:_scrollView];

    _rootStack = [[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 330, 100)];
    _rootStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    _rootStack.alignment = NSLayoutAttributeLeading;
    _rootStack.spacing = 6.0;
    _rootStack.edgeInsets = NSEdgeInsetsMake(12, 12, 12, 12);
    _rootStack.translatesAutoresizingMaskIntoConstraints = NO;

    NSView *docView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 330, 100)];
    docView.translatesAutoresizingMaskIntoConstraints = NO;
    [docView addSubview:_rootStack];

    [NSLayoutConstraint activateConstraints:@[
        [_rootStack.topAnchor constraintEqualToAnchor:docView.topAnchor],
        [_rootStack.leadingAnchor constraintEqualToAnchor:docView.leadingAnchor],
        [_rootStack.trailingAnchor constraintEqualToAnchor:docView.trailingAnchor],
        [_rootStack.bottomAnchor constraintEqualToAnchor:docView.bottomAnchor],
        [docView.widthAnchor constraintEqualToConstant:330]
    ]];

    _scrollView.documentView = docView;
}

- (NSTextField *)makeLabel:(NSString *)text size:(CGFloat)size weight:(NSFontWeight)weight color:(NSColor *)color {
    NSTextField *lbl = [NSTextField labelWithString:text ?: @""];
    lbl.font = [NSFont systemFontOfSize:size weight:weight];
    lbl.textColor = color ?: [NSColor labelColor];
    lbl.lineBreakMode = NSLineBreakByTruncatingTail;
    return lbl;
}

- (NSView *)makeDivider {
    NSBox *box = [[NSBox alloc] init];
    box.boxType = NSBoxSeparator;
    [box.widthAnchor constraintEqualToConstant:306].active = YES;
    return box;
}

- (void)onFanModeChanged:(NSSegmentedControl *)sender {
    NSInteger fanIdx = sender.tag;
    SMCFanInfo *fan = nil;
    for (SMCFanInfo *f in _lastSnapshot.fans) {
        if (f.index == fanIdx) { fan = f; break; }
    }
    double minRPM = fan ? fan.minRPM : 1000.0;
    double maxRPM = fan ? fan.maxRPM : 5000.0;
    FanConfig *cfg = [[FanController sharedController] configForFanIndex:fanIdx defaultMinRPM:minRPM maxRPM:maxRPM];
    cfg.mode = (FanControlMode)sender.selectedSegment;
    [[FanController sharedController] setConfig:cfg];
    [self updateWithSnapshot:_lastSnapshot];
}

- (void)onFixedRPMChanged:(NSSlider *)sender {
    NSInteger fanIdx = sender.tag;
    FanConfig *cfg = [[FanController sharedController] configForFanIndex:fanIdx defaultMinRPM:sender.minValue maxRPM:sender.maxValue];
    cfg.fixedRPM = round(sender.doubleValue);
    [[FanController sharedController] setConfig:cfg];
    [self updateWithSnapshot:_lastSnapshot];
}

- (void)onCurveSensorChanged:(NSPopUpButton *)sender {
    NSInteger fanIdx = sender.tag;
    NSString *key = sender.selectedItem.representedObject;
    if (!key) return;
    FanConfig *cfg = [[FanController sharedController] configForFanIndex:fanIdx defaultMinRPM:1000 maxRPM:5000];
    cfg.sensorKey = key;
    [[FanController sharedController] setConfig:cfg];
    [self updateWithSnapshot:_lastSnapshot];
}

- (void)onCurveStartChanged:(NSStepper *)sender {
    NSInteger fanIdx = sender.tag;
    FanConfig *cfg = [[FanController sharedController] configForFanIndex:fanIdx defaultMinRPM:1000 maxRPM:5000];
    cfg.startTempCelsius = sender.doubleValue;
    if (cfg.maxTempCelsius <= cfg.startTempCelsius + 5.0) {
        cfg.maxTempCelsius = cfg.startTempCelsius + 5.0;
    }
    [[FanController sharedController] setConfig:cfg];
    [self updateWithSnapshot:_lastSnapshot];
}

- (void)onCurveMaxChanged:(NSStepper *)sender {
    NSInteger fanIdx = sender.tag;
    FanConfig *cfg = [[FanController sharedController] configForFanIndex:fanIdx defaultMinRPM:1000 maxRPM:5000];
    cfg.maxTempCelsius = MAX(cfg.startTempCelsius + 5.0, sender.doubleValue);
    [[FanController sharedController] setConfig:cfg];
    [self updateWithSnapshot:_lastSnapshot];
}

- (NSView *)makeFanRow:(SMCFanInfo *)fan {
    NSView *card = [[NSView alloc] init];
    card.wantsLayer = YES;
    card.layer.cornerRadius = 8.0;
    card.layer.backgroundColor = [NSColor controlBackgroundColor].CGColor;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [card.widthAnchor constraintEqualToConstant:306].active = YES;

    FanController *fc = [FanController sharedController];
    FanConfig *cfg = [fc configForFanIndex:fan.index defaultMinRPM:fan.minRPM maxRPM:fan.maxRPM];
    NSString *conflict = fc.conflictingAppName;
    BOOL helperOK = ([HelperClient sharedClient].status == FanlineHelperStatusRunning);
    BOOL canControl = (conflict == nil && helperOK);

    NSTextField *nameLbl = [self makeLabel:fan.name size:12.5 weight:NSFontWeightSemibold color:[NSColor labelColor]];
    NSString *modeStr = L(@"Auto");
    if (canControl) {
        if (cfg.mode == FanControlModeFixed) modeStr = L(@"Fixed");
        else if (cfg.mode == FanControlModeSensorBased) modeStr = L(@"Sensor");
    } else if (fan.isManual) {
        modeStr = L(@"Manual");
    }
    NSString *rpmStr = [NSString stringWithFormat:@"%@ RPM · %@", [FanlinePrefs formatRPM:fan.actualRPM], modeStr];
    NSTextField *rpmLbl = [self makeLabel:rpmStr size:12.0 weight:NSFontWeightMedium color:[NSColor secondaryLabelColor]];
    rpmLbl.alignment = NSTextAlignmentRight;

    NSStackView *topRow = [NSStackView stackViewWithViews:@[nameLbl, rpmLbl]];
    topRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    topRow.distribution = NSStackViewDistributionFill;

    NSProgressIndicator *bar = [[NSProgressIndicator alloc] init];
    bar.indeterminate = NO;
    bar.style = NSProgressIndicatorStyleBar;
    bar.minValue = fan.minRPM;
    bar.maxValue = (fan.maxRPM > fan.minRPM) ? fan.maxRPM : (fan.minRPM + 1.0);
    bar.doubleValue = MAX(fan.minRPM, MIN(fan.maxRPM, fan.actualRPM));
    bar.controlSize = NSControlSizeSmall;

    NSSegmentedControl *modeSeg = [NSSegmentedControl segmentedControlWithLabels:@[L(@"Auto"), L(@"Fixed"), L(@"Sensor")]
                                                                   trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                         target:self
                                                                         action:@selector(onFanModeChanged:)];
    modeSeg.tag = fan.index;
    modeSeg.controlSize = NSControlSizeSmall;
    modeSeg.selectedSegment = canControl ? cfg.mode : FanControlModeAuto;
    modeSeg.enabled = canControl;

    NSMutableArray<NSView *> *rows = [NSMutableArray arrayWithObjects:topRow, bar, modeSeg, nil];

    if (conflict) {
        NSString *msg = [NSString stringWithFormat:L(@"Read-only: %@ is controlling fans."), conflict];
        NSTextField *reasonLbl = [self makeLabel:msg size:11.0 weight:NSFontWeightRegular color:[NSColor systemOrangeColor]];
        reasonLbl.maximumNumberOfLines = 2;
        [rows addObject:reasonLbl];
    } else if ([HelperClient sharedClient].status == FanlineHelperStatusNeedsUpdate) {
        NSTextField *reasonLbl = [self makeLabel:L(@"Read-only: update fan driver in Settings to control fans.") size:11.0 weight:NSFontWeightRegular color:[NSColor systemOrangeColor]];
        reasonLbl.maximumNumberOfLines = 2;
        [rows addObject:reasonLbl];
    } else if (!helperOK) {
        NSTextField *reasonLbl = [self makeLabel:L(@"Read-only: install fan helper in Settings to control fans.") size:11.0 weight:NSFontWeightRegular color:[NSColor secondaryLabelColor]];
        reasonLbl.maximumNumberOfLines = 2;
        [rows addObject:reasonLbl];
    } else if (cfg.mode == FanControlModeFixed) {
        NSSlider *slider = [NSSlider sliderWithValue:MAX(fan.minRPM, MIN(fan.maxRPM, cfg.fixedRPM))
                                           minValue:fan.minRPM
                                           maxValue:(fan.maxRPM > fan.minRPM ? fan.maxRPM : fan.minRPM + 1.0)
                                             target:self
                                             action:@selector(onFixedRPMChanged:)];
        slider.tag = fan.index;
        slider.continuous = NO;
        slider.controlSize = NSControlSizeSmall;
        NSTextField *targetLbl = [self makeLabel:[NSString stringWithFormat:@"%@: %@ RPM", L(@"Target"), [FanlinePrefs formatRPM:cfg.fixedRPM]]
                                            size:11.0
                                          weight:NSFontWeightRegular
                                           color:[NSColor secondaryLabelColor]];
        [rows addObject:slider];
        [rows addObject:targetLbl];
    } else if (cfg.mode == FanControlModeSensorBased) {
        NSPopUpButton *sensorPop = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        sensorPop.controlSize = NSControlSizeSmall;
        sensorPop.tag = fan.index;
        sensorPop.target = self;
        sensorPop.action = @selector(onCurveSensorChanged:);
        NSArray<SensorEntry *> *sensors = _lastSnapshot.sensors ?: @[];
        for (SensorEntry *e in sensors) {
            if (e.group == SensorGroupCPU || e.group == SensorGroupGPU || e.group == SensorGroupSSD) {
                NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:e.displayName action:nil keyEquivalent:@""];
                it.representedObject = e.rawKey;
                [sensorPop.menu addItem:it];
                if ([e.rawKey isEqualToString:cfg.sensorKey]) {
                    [sensorPop selectItem:it];
                }
            }
        }
        if (sensorPop.numberOfItems == 0) {
            NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:L(@"CPU Die Average") action:nil keyEquivalent:@""];
            it.representedObject = @"power_manager_die_average";
            [sensorPop.menu addItem:it];
        }

        NSTextField *startLbl = [self makeLabel:[NSString stringWithFormat:@"%@: %@", L(@"Start"), [FanlinePrefs formatTemp:cfg.startTempCelsius]]
                                           size:11.0 weight:NSFontWeightRegular color:[NSColor secondaryLabelColor]];
        NSStepper *startStep = [[NSStepper alloc] init];
        startStep.controlSize = NSControlSizeSmall;
        startStep.minValue = 30.0;
        startStep.maxValue = 90.0;
        startStep.increment = 5.0;
        startStep.doubleValue = cfg.startTempCelsius;
        startStep.tag = fan.index;
        startStep.target = self;
        startStep.action = @selector(onCurveStartChanged:);

        NSTextField *maxLbl = [self makeLabel:[NSString stringWithFormat:@"%@: %@", L(@"Max"), [FanlinePrefs formatTemp:cfg.maxTempCelsius]]
                                         size:11.0 weight:NSFontWeightRegular color:[NSColor secondaryLabelColor]];
        NSStepper *maxStep = [[NSStepper alloc] init];
        maxStep.controlSize = NSControlSizeSmall;
        maxStep.minValue = 40.0;
        maxStep.maxValue = 100.0;
        maxStep.increment = 5.0;
        maxStep.doubleValue = cfg.maxTempCelsius;
        maxStep.tag = fan.index;
        maxStep.target = self;
        maxStep.action = @selector(onCurveMaxChanged:);

        NSStackView *curveRow = [NSStackView stackViewWithViews:@[startLbl, startStep, maxLbl, maxStep]];
        curveRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        curveRow.spacing = 4.0;

        [rows addObject:sensorPop];
        [rows addObject:curveRow];
    }

    NSStackView *stack = [NSStackView stackViewWithViews:rows];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 5.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:8],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-8],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10],
        [topRow.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [bar.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [modeSeg.widthAnchor constraintEqualToAnchor:stack.widthAnchor]
    ]];

    return card;
}

- (void)onToggleGroup:(NSButton *)sender {
    NSNumber *grp = @(sender.tag);
    if ([_expandedGroups containsObject:grp]) {
        [_expandedGroups removeObject:grp];
    } else {
        [_expandedGroups addObject:grp];
    }
    [self updateWithSnapshot:_lastSnapshot];
}

- (NSView *)makeGroupRow:(SensorGroupSummary *)group {
    BOOL expanded = [_expandedGroups containsObject:@(group.group)];

    NSButton *headerBtn = [[NSButton alloc] init];
    headerBtn.bordered = NO;
    headerBtn.bezelStyle = NSBezelStyleInline;
    headerBtn.title = @"";
    headerBtn.tag = group.group;
    headerBtn.target = self;
    headerBtn.action = @selector(onToggleGroup:);
    headerBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [headerBtn.widthAnchor constraintEqualToConstant:306].active = YES;
    [headerBtn.heightAnchor constraintEqualToConstant:26].active = YES;

    NSString *chevron = expanded ? @"▾" : @"▸";
    NSTextField *titleLbl = [self makeLabel:[NSString stringWithFormat:@"%@ %@", chevron, group.title]
                                       size:12.5
                                     weight:NSFontWeightMedium
                                      color:[NSColor labelColor]];

    NSString *valText = nil;
    if (group.group == SensorGroupCPU && fabs(group.maxCelsius - group.representativeCelsius) >= 0.5) {
        valText = [NSString stringWithFormat:@"%@ (%@ %@)",
                   [FanlinePrefs formatTemp:group.representativeCelsius],
                   L(@"max"),
                   [FanlinePrefs formatTemp:group.maxCelsius]];
    } else {
        valText = [FanlinePrefs formatTemp:group.representativeCelsius];
    }

    NSColor *valColor = [NSColor labelColor];
    if (group.representativeCelsius >= [FanlinePrefs redThresholdCelsius]) {
        valColor = [NSColor systemRedColor];
    } else if (group.representativeCelsius >= [FanlinePrefs orangeThresholdCelsius]) {
        valColor = [NSColor systemOrangeColor];
    }
    NSTextField *valLbl = [self makeLabel:valText size:12.5 weight:NSFontWeightSemibold color:valColor];
    valLbl.alignment = NSTextAlignmentRight;

    titleLbl.translatesAutoresizingMaskIntoConstraints = NO;
    valLbl.translatesAutoresizingMaskIntoConstraints = NO;
    [headerBtn addSubview:titleLbl];
    [headerBtn addSubview:valLbl];

    [NSLayoutConstraint activateConstraints:@[
        [titleLbl.leadingAnchor constraintEqualToAnchor:headerBtn.leadingAnchor constant:2],
        [titleLbl.centerYAnchor constraintEqualToAnchor:headerBtn.centerYAnchor],
        [valLbl.trailingAnchor constraintEqualToAnchor:headerBtn.trailingAnchor constant:-2],
        [valLbl.centerYAnchor constraintEqualToAnchor:headerBtn.centerYAnchor],
        [titleLbl.trailingAnchor constraintLessThanOrEqualToAnchor:valLbl.leadingAnchor constant:-8]
    ]];

    if (!expanded) {
        return headerBtn;
    }

    NSMutableArray<NSView *> *rows = [NSMutableArray arrayWithObject:headerBtn];
    for (SensorEntry *entry in group.sensors) {
        NSView *subRow = [[NSView alloc] init];
        subRow.translatesAutoresizingMaskIntoConstraints = NO;
        [subRow.widthAnchor constraintEqualToConstant:306].active = YES;
        [subRow.heightAnchor constraintEqualToConstant:20].active = YES;

        NSString *nameText = [entry.displayName isEqualToString:entry.rawKey]
            ? entry.rawKey
            : [NSString stringWithFormat:@"%@ (%@)", entry.displayName, entry.rawKey];
        NSTextField *sName = [self makeLabel:nameText size:11.0 weight:NSFontWeightRegular color:[NSColor secondaryLabelColor]];
        NSTextField *sVal = [self makeLabel:[FanlinePrefs formatTemp:entry.celsius] size:11.0 weight:NSFontWeightMedium color:[NSColor labelColor]];
        sVal.alignment = NSTextAlignmentRight;

        sName.translatesAutoresizingMaskIntoConstraints = NO;
        sVal.translatesAutoresizingMaskIntoConstraints = NO;
        [subRow addSubview:sName];
        [subRow addSubview:sVal];

        [NSLayoutConstraint activateConstraints:@[
            [sName.leadingAnchor constraintEqualToAnchor:subRow.leadingAnchor constant:16],
            [sName.centerYAnchor constraintEqualToAnchor:subRow.centerYAnchor],
            [sVal.trailingAnchor constraintEqualToAnchor:subRow.trailingAnchor constant:-4],
            [sVal.centerYAnchor constraintEqualToAnchor:subRow.centerYAnchor],
            [sName.trailingAnchor constraintLessThanOrEqualToAnchor:sVal.leadingAnchor constant:-6]
        ]];
        [rows addObject:subRow];
    }

    NSStackView *wrap = [NSStackView stackViewWithViews:rows];
    wrap.orientation = NSUserInterfaceLayoutOrientationVertical;
    wrap.alignment = NSLayoutAttributeLeading;
    wrap.spacing = 2.0;
    return wrap;
}

- (void)onSettingsClicked:(id)sender {
    if (self.onOpenSettings) self.onOpenSettings();
}

- (void)onUpdatesClicked:(id)sender {
    if (self.onCheckForUpdates) self.onCheckForUpdates();
}

- (void)onQuitClicked:(id)sender {
    [NSApp terminate:nil];
}

- (void)updateWithSnapshot:(nullable SensorSnapshot *)snapshot {
    _lastSnapshot = snapshot;
    if (!_rootStack) return;

    for (NSView *v in [_rootStack.arrangedSubviews copy]) {
        [_rootStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }

    // 1. Fans section
    [_rootStack addArrangedSubview:[self makeLabel:L(@"FANS") size:11.0 weight:NSFontWeightBold color:[NSColor secondaryLabelColor]]];
    if (!snapshot || snapshot.fans.count == 0) {
        [_rootStack addArrangedSubview:[self makeLabel:L(@"This Mac has no fans.") size:12.0 weight:NSFontWeightRegular color:[NSColor secondaryLabelColor]]];
    } else {
        for (SMCFanInfo *f in snapshot.fans) {
            [_rootStack addArrangedSubview:[self makeFanRow:f]];
        }
    }

    [_rootStack addArrangedSubview:[self makeDivider]];

    // 2. Temperatures section
    [_rootStack addArrangedSubview:[self makeLabel:L(@"TEMPERATURES") size:11.0 weight:NSFontWeightBold color:[NSColor secondaryLabelColor]]];
    if (!snapshot || snapshot.groups.count == 0) {
        [_rootStack addArrangedSubview:[self makeLabel:L(@"Reading sensors…") size:12.0 weight:NSFontWeightRegular color:[NSColor secondaryLabelColor]]];
    } else {
        for (SensorGroupSummary *g in snapshot.groups) {
            [_rootStack addArrangedSubview:[self makeGroupRow:g]];
        }
    }

    [_rootStack addArrangedSubview:[self makeDivider]];

    // 3. Footer actions
    NSButton *settingsBtn = [NSButton buttonWithTitle:L(@"Settings…") target:self action:@selector(onSettingsClicked:)];
    settingsBtn.bezelStyle = NSBezelStyleRounded;
    NSButton *updateBtn = [NSButton buttonWithTitle:L(@"Check for Updates…") target:self action:@selector(onUpdatesClicked:)];
    updateBtn.bezelStyle = NSBezelStyleRounded;
    NSButton *quitBtn = [NSButton buttonWithTitle:L(@"Quit") target:self action:@selector(onQuitClicked:)];
    quitBtn.bezelStyle = NSBezelStyleRounded;

    NSStackView *footer = [NSStackView stackViewWithViews:@[settingsBtn, updateBtn, quitBtn]];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    footer.spacing = 6.0;
    [_rootStack addArrangedSubview:footer];

    [_rootStack layoutSubtreeIfNeeded];
    CGFloat contentH = _rootStack.fittingSize.height;
    CGFloat maxH = 520.0;
    CGFloat finalH = MIN(MAX(contentH, 160.0), maxH);
    self.preferredContentSize = NSMakeSize(330, finalH);
}

@end

@interface StatusItemController () <NSPopoverDelegate>
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSPopover *popover;
@property (nonatomic, strong) FanlinePopoverViewController *popoverVC;
@property (nonatomic, strong) id eventMonitor;
@property (nonatomic, copy) NSString *lastStatusText;
@property (nonatomic, assign) NSInteger lastColorLevel;
@property (nonatomic, assign) FanlineMenuDisplayStyle lastDisplayStyle;
@end

@implementation StatusItemController

- (instancetype)init {
    self = [super init];
    if (self) {
        _statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
        _statusItem.button.target = self;
        _statusItem.button.action = @selector(togglePopover:);
        [self updateStatusButtonWithSnapshot:nil];

        _popoverVC = [[FanlinePopoverViewController alloc] init];
        __weak typeof(self) weakSelf = self;
        _popoverVC.onOpenSettings = ^{
            [weakSelf closePopover];
            if (weakSelf.onOpenSettings) weakSelf.onOpenSettings();
        };
        _popoverVC.onCheckForUpdates = ^{
            [weakSelf closePopover];
            if (weakSelf.onCheckForUpdates) weakSelf.onCheckForUpdates();
        };

        _popover = [[NSPopover alloc] init];
        _popover.contentViewController = _popoverVC;
        _popover.behavior = NSPopoverBehaviorTransient;
        _popover.delegate = self;

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onSensorsUpdated:)
                                                     name:FanlineSensorsDidUpdateNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onSensorsUpdated:)
                                                     name:FanlinePrefsDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (_eventMonitor) [NSEvent removeMonitor:_eventMonitor];
}

- (void)onSensorsUpdated:(NSNotification *)note {
    SensorSnapshot *snap = [SensorMonitor sharedMonitor].latestSnapshot;
    [self updateStatusButtonWithSnapshot:snap];
    if (_popover.isShown) {
        [_popoverVC updateWithSnapshot:snap];
    }
}

- (void)updateStatusButtonWithSnapshot:(nullable SensorSnapshot *)snapshot {
    NSStatusBarButton *btn = _statusItem.button;
    if (!btn) return;

    if (!btn.image) {
        NSImage *img = [NSImage imageWithSystemSymbolName:@"fan" accessibilityDescription:@"Fanline"];
        if (!img) {
            img = [NSImage imageWithSystemSymbolName:@"thermometer.medium" accessibilityDescription:@"Fanline"];
        }
        if (img) {
            [img setTemplate:YES];
            btn.image = img;
            btn.imagePosition = NSImageLeft;
        }
    }

    NSString *sensorKey = [FanlinePrefs menuSensorKey];
    SensorEntry *selected = [snapshot sensorForRawKey:sensorKey];
    NSNumber *tempNum = selected ? @(selected.celsius) : snapshot.cpuAverageCelsius;
    if (!tempNum) {
        if (![_lastStatusText isEqualToString:@" --°"]) {
            _lastStatusText = @" --°";
            btn.title = @" --°";
        }
        return;
    }

    double celsius = tempNum.doubleValue;
    NSInteger colorLevel = 0;
    NSColor *textColor = [NSColor labelColor];
    if (celsius >= [FanlinePrefs redThresholdCelsius]) {
        colorLevel = 2;
        textColor = [NSColor systemRedColor];
    } else if (celsius >= [FanlinePrefs orangeThresholdCelsius]) {
        colorLevel = 1;
        textColor = [NSColor systemOrangeColor];
    }

    NSString *tempStr = [FanlinePrefs formatTempShort:celsius];
    SMCFanInfo *primaryFan = snapshot.fans.firstObject;
    FanlineMenuDisplayStyle style = [FanlinePrefs menuDisplayStyle];

    NSString *displayText = nil;
    if (style == FanlineMenuDisplayStyleTwoLines && primaryFan) {
        displayText = [NSString stringWithFormat:@"%@\n%@", tempStr, [FanlinePrefs formatRPM:primaryFan.actualRPM]];
    } else if (style == FanlineMenuDisplayStyleTempAndRPM && primaryFan) {
        displayText = [NSString stringWithFormat:@" %@ · %@", tempStr, [FanlinePrefs formatRPM:primaryFan.actualRPM]];
    } else {
        displayText = [NSString stringWithFormat:@" %@", tempStr];
    }

    if ([_lastStatusText isEqualToString:displayText] &&
        _lastColorLevel == colorLevel &&
        _lastDisplayStyle == style) {
        return;
    }

    _lastStatusText = displayText;
    _lastColorLevel = colorLevel;
    _lastDisplayStyle = style;

    if (style == FanlineMenuDisplayStyleTwoLines && primaryFan) {
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.maximumLineHeight = 10.5;
        ps.minimumLineHeight = 10.5;
        ps.alignment = NSTextAlignmentCenter;

        btn.attributedTitle = [[NSAttributedString alloc] initWithString:displayText attributes:@{
            NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:9.5 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: textColor,
            NSParagraphStyleAttributeName: ps
        }];
    } else {
        btn.attributedTitle = [[NSAttributedString alloc] initWithString:displayText attributes:@{
            NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:12.5 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: textColor
        }];
    }
}

- (void)popoverWillShow:(NSNotification *)notification {
    [SensorMonitor sharedMonitor].fullScanEnabled = YES;
}

- (void)popoverDidClose:(NSNotification *)notification {
    [SensorMonitor sharedMonitor].fullScanEnabled = NO;
}

- (void)togglePopover:(id)sender {
    if (_popover.isShown) {
        [self closePopover];
    } else {
        [SensorMonitor sharedMonitor].fullScanEnabled = YES;
        [_popoverVC updateWithSnapshot:[SensorMonitor sharedMonitor].latestSnapshot];
        [_popover showRelativeToRect:_statusItem.button.bounds ofView:_statusItem.button preferredEdge:NSRectEdgeMinY];
        [NSApp activateIgnoringOtherApps:YES];
    }
}

- (void)closePopover {
    if (_popover.isShown) {
        [_popover performClose:nil];
    }
}

@end
