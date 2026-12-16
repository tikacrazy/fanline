#import "StatusItemController.h"
#import "SensorMonitor.h"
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

- (NSView *)makeFanRow:(SMCFanInfo *)fan {
    NSView *card = [[NSView alloc] init];
    card.wantsLayer = YES;
    card.layer.cornerRadius = 8.0;
    card.layer.backgroundColor = [NSColor controlBackgroundColor].CGColor;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [card.widthAnchor constraintEqualToConstant:306].active = YES;

    NSTextField *nameLbl = [self makeLabel:fan.name size:12.5 weight:NSFontWeightSemibold color:[NSColor labelColor]];
    NSString *modeStr = fan.isManual ? L(@"Manual") : L(@"Auto");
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

    NSString *rangeStr = [NSString stringWithFormat:@"%@ – %@ RPM",
                          [FanlinePrefs formatRPM:fan.minRPM],
                          [FanlinePrefs formatRPM:fan.maxRPM]];
    NSTextField *rangeLbl = [self makeLabel:rangeStr size:10.5 weight:NSFontWeightRegular color:[NSColor tertiaryLabelColor]];

    NSStackView *stack = [NSStackView stackViewWithViews:@[topRow, bar, rangeLbl]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 4.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:8],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-8],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10],
        [topRow.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [bar.widthAnchor constraintEqualToAnchor:stack.widthAnchor]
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

@interface StatusItemController ()
@property (nonatomic, strong) NSStatusItem *statusItem;
@property (nonatomic, strong) NSPopover *popover;
@property (nonatomic, strong) FanlinePopoverViewController *popoverVC;
@property (nonatomic, strong) id eventMonitor;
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

    NSImage *img = [NSImage imageWithSystemSymbolName:@"fan" accessibilityDescription:@"Fanline"];
    if (!img) {
        img = [NSImage imageWithSystemSymbolName:@"thermometer.medium" accessibilityDescription:@"Fanline"];
    }
    if (img) {
        [img setTemplate:YES];
        btn.image = img;
        btn.imagePosition = NSImageLeft;
    }

    NSString *sensorKey = [FanlinePrefs menuSensorKey];
    SensorEntry *selected = [snapshot sensorForRawKey:sensorKey];
    NSNumber *tempNum = selected ? @(selected.celsius) : snapshot.cpuAverageCelsius;
    if (!tempNum) {
        btn.title = @" --°";
        return;
    }

    double celsius = tempNum.doubleValue;
    NSColor *textColor = [NSColor labelColor];
    if (celsius >= [FanlinePrefs redThresholdCelsius]) {
        textColor = [NSColor systemRedColor];
    } else if (celsius >= [FanlinePrefs orangeThresholdCelsius]) {
        textColor = [NSColor systemOrangeColor];
    }

    NSString *tempStr = [FanlinePrefs formatTempShort:celsius];
    SMCFanInfo *primaryFan = snapshot.fans.firstObject;
    FanlineMenuDisplayStyle style = [FanlinePrefs menuDisplayStyle];

    if (style == FanlineMenuDisplayStyleTwoLines && primaryFan) {
        NSString *line2 = [FanlinePrefs formatRPM:primaryFan.actualRPM];
        NSString *combined = [NSString stringWithFormat:@"%@\n%@", tempStr, line2];
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.maximumLineHeight = 10.5;
        ps.minimumLineHeight = 10.5;
        ps.alignment = NSTextAlignmentCenter;

        NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:combined attributes:@{
            NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:9.5 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: textColor,
            NSParagraphStyleAttributeName: ps
        }];
        btn.attributedTitle = attr;
    } else if (style == FanlineMenuDisplayStyleTempAndRPM && primaryFan) {
        NSString *text = [NSString stringWithFormat:@" %@ · %@", tempStr, [FanlinePrefs formatRPM:primaryFan.actualRPM]];
        btn.attributedTitle = [[NSAttributedString alloc] initWithString:text attributes:@{
            NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:12.5 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: textColor
        }];
    } else {
        NSString *text = [NSString stringWithFormat:@" %@", tempStr];
        btn.attributedTitle = [[NSAttributedString alloc] initWithString:text attributes:@{
            NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:12.5 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: textColor
        }];
    }
}

- (void)togglePopover:(id)sender {
    if (_popover.isShown) {
        [self closePopover];
    } else {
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
