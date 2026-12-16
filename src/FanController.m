#import "FanController.h"
#import "FanCurve.h"
#import "ConflictDetector.h"
#import "HelperClient.h"
#import "Prefs.h"
#import "Localization.h"
#import <AppKit/AppKit.h>
#include <math.h>

NSString * const FanlineFanControllerDidUpdateNotification = @"FanlineFanControllerDidUpdateNotification";
NSString * const FanlineThermalProtectionTriggeredNotification = @"FanlineThermalProtectionTriggeredNotification";

@implementation FanConfig

- (instancetype)init {
    self = [super init];
    if (self) {
        _mode = FanControlModeAuto;
        _fixedRPM = 2000.0;
        _sensorKey = @"power_manager_die_average";
        _startTempCelsius = 55.0;
        _maxTempCelsius = 85.0;
    }
    return self;
}

- (NSDictionary *)toDictionary {
    return @{
        @"mode": @(self.mode),
        @"fixedRPM": @(self.fixedRPM),
        @"sensorKey": self.sensorKey ?: @"power_manager_die_average",
        @"startTempCelsius": @(self.startTempCelsius),
        @"maxTempCelsius": @(self.maxTempCelsius)
    };
}

+ (instancetype)fromDictionary:(NSDictionary *)dict fanIndex:(NSInteger)index {
    FanConfig *cfg = [[FanConfig alloc] init];
    cfg.fanIndex = index;
    if (![dict isKindOfClass:[NSDictionary class]]) return cfg;

    id m = dict[@"mode"];
    if ([m respondsToSelector:@selector(integerValue)]) {
        NSInteger mv = [m integerValue];
        if (mv >= 0 && mv <= 2) cfg.mode = (FanControlMode)mv;
    }
    id f = dict[@"fixedRPM"];
    if ([f respondsToSelector:@selector(doubleValue)]) cfg.fixedRPM = [f doubleValue];
    id s = dict[@"sensorKey"];
    if ([s isKindOfClass:[NSString class]] && [s length] > 0) cfg.sensorKey = s;
    id st = dict[@"startTempCelsius"];
    if ([st respondsToSelector:@selector(doubleValue)]) cfg.startTempCelsius = [st doubleValue];
    id mx = dict[@"maxTempCelsius"];
    if ([mx respondsToSelector:@selector(doubleValue)]) cfg.maxTempCelsius = [mx doubleValue];
    return cfg;
}

@end

@interface FanController ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, FanConfig *> *configs;
@property (nonatomic, copy, readwrite, nullable) NSString *conflictingAppName;
@property (nonatomic, assign, readwrite) BOOL thermalProtectionTriggered;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *lastSentRPM;
@property (nonatomic, assign) BOOL started;
@property (nonatomic, assign) BOOL didPromptHelperUpdate;
@end

@implementation FanController

+ (instancetype)sharedController {
    static FanController *sInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sInstance = [[FanController alloc] init];
    });
    return sInstance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _configs = [NSMutableDictionary dictionary];
        _lastSentRPM = [NSMutableDictionary dictionary];
        [self loadConfigs];
    }
    return self;
}

- (void)loadConfigs {
    NSDictionary *saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey:FanlineFanConfigsKey];
    if (![saved isKindOfClass:[NSDictionary class]]) return;
    for (NSString *key in saved) {
        NSInteger idx = [key integerValue];
        FanConfig *cfg = [FanConfig fromDictionary:saved[key] fanIndex:idx];
        _configs[key] = cfg;
    }
}

- (void)saveConfigs {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    for (NSString *key in _configs) {
        dict[key] = [_configs[key] toDictionary];
    }
    [[NSUserDefaults standardUserDefaults] setObject:dict forKey:FanlineFanConfigsKey];
}

- (void)start {
    if (_started) return;
    _started = YES;
    _conflictingAppName = [ConflictDetector detectConflictingFanApp];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onSensorsUpdated:)
                                                 name:FanlineSensorsDidUpdateNotification
                                               object:nil];
    [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self
                                                           selector:@selector(onSystemDidWake:)
                                                               name:NSWorkspaceDidWakeNotification
                                                             object:nil];
}

- (void)stop {
    if (!_started) return;
    _started = NO;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self];
    if (!_conflictingAppName && [HelperClient sharedClient].status == FanlineHelperStatusRunning) {
        [[HelperClient sharedClient] resetAllFansWithCompletion:nil];
    }
}

- (FanConfig *)configForFanIndex:(NSInteger)index defaultMinRPM:(double)minRPM maxRPM:(double)maxRPM {
    NSString *key = [NSString stringWithFormat:@"%ld", (long)index];
    FanConfig *cfg = _configs[key];
    if (!cfg) {
        cfg = [[FanConfig alloc] init];
        cfg.fanIndex = index;
        cfg.fixedRPM = round((minRPM + maxRPM) / 2.0);
        _configs[key] = cfg;
    }
    return cfg;
}

- (void)setConfig:(FanConfig *)config {
    if (!config) return;
    NSString *key = [NSString stringWithFormat:@"%ld", (long)config.fanIndex];
    _configs[key] = config;
    [_lastSentRPM removeObjectForKey:@(config.fanIndex)];
    _thermalProtectionTriggered = NO;
    [self saveConfigs];
    [self applyConfig:config snapshot:[SensorMonitor sharedMonitor].latestSnapshot force:YES];
    [[NSNotificationCenter defaultCenter] postNotificationName:FanlineFanControllerDidUpdateNotification object:self];
}

- (void)resetAllToAuto {
    for (NSString *key in _configs) {
        _configs[key].mode = FanControlModeAuto;
    }
    [_lastSentRPM removeAllObjects];
    [self saveConfigs];
    if ([HelperClient sharedClient].status == FanlineHelperStatusRunning && !_conflictingAppName) {
        [[HelperClient sharedClient] resetAllFansWithCompletion:nil];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:FanlineFanControllerDidUpdateNotification object:self];
}

- (BOOL)hasAnyManualFan {
    for (NSString *key in _configs) {
        if (_configs[key].mode != FanControlModeAuto) return YES;
    }
    return NO;
}

- (BOOL)evaluateThermalProtectionWithCPUMax:(double)cpuMaxCelsius {
    if (isfinite(cpuMaxCelsius) && cpuMaxCelsius >= 100.0 && [self hasAnyManualFan]) {
        _thermalProtectionTriggered = YES;
        [self resetAllToAuto];
        [[NSNotificationCenter defaultCenter] postNotificationName:FanlineThermalProtectionTriggeredNotification object:self];
        return YES;
    }
    return NO;
}

- (void)onSystemDidWake:(NSNotification *)note {
    [_lastSentRPM removeAllObjects];
    SensorSnapshot *snap = [SensorMonitor sharedMonitor].latestSnapshot;
    if (!snap) return;
    for (SMCFanInfo *fan in snap.fans) {
        FanConfig *cfg = [self configForFanIndex:fan.index defaultMinRPM:fan.minRPM maxRPM:fan.maxRPM];
        [self applyConfig:cfg snapshot:snap force:YES];
    }
}

- (void)onSensorsUpdated:(NSNotification *)note {
    NSString *prevConflict = _conflictingAppName;
    NSString *newConflict = [ConflictDetector detectConflictingFanApp];
    if (prevConflict == nil && newConflict != nil) {
        // Another fan control app just started: return fans to Auto before switching read-only.
        if ([HelperClient sharedClient].status == FanlineHelperStatusRunning) {
            [[HelperClient sharedClient] resetAllFansWithCompletion:nil];
        }
        [_lastSentRPM removeAllObjects];
    }
    _conflictingAppName = newConflict;
    if ((prevConflict == nil) != (_conflictingAppName == nil) ||
        (prevConflict && ![prevConflict isEqualToString:_conflictingAppName])) {
        [[NSNotificationCenter defaultCenter] postNotificationName:FanlineFanControllerDidUpdateNotification object:self];
    }

    SensorSnapshot *snap = [SensorMonitor sharedMonitor].latestSnapshot;
    if (!snap) return;

    if (snap.cpuMaxCelsius && [self evaluateThermalProtectionWithCPUMax:snap.cpuMaxCelsius.doubleValue]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSAlert *alert = [[NSAlert alloc] init];
            alert.alertStyle = NSAlertStyleWarning;
            alert.messageText = L(@"Thermal Protection Activated");
            alert.informativeText = L(@"CPU temperature exceeded 100°C. Fanline returned all fans to Automatic mode for safety.");
            [alert addButtonWithTitle:L(@"OK")];
            [NSApp activateIgnoringOtherApps:YES];
            [alert runModal];
        });
        return;
    }

    for (SMCFanInfo *fan in snap.fans) {
        FanConfig *cfg = [self configForFanIndex:fan.index defaultMinRPM:fan.minRPM maxRPM:fan.maxRPM];
        [self applyConfig:cfg snapshot:snap force:NO];
    }
}

- (void)applyConfig:(FanConfig *)cfg snapshot:(nullable SensorSnapshot *)snap force:(BOOL)force {
    if (_conflictingAppName) return;
    FanlineHelperStatus helperStatus = [HelperClient sharedClient].status;
    if (helperStatus != FanlineHelperStatusRunning) {
        if (helperStatus == FanlineHelperStatusNeedsUpdate &&
            cfg.mode != FanControlModeAuto &&
            !_didPromptHelperUpdate) {
            _didPromptHelperUpdate = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                NSAlert *alert = [[NSAlert alloc] init];
                alert.alertStyle = NSAlertStyleInformational;
                alert.messageText = L(@"Fan Driver Update Required");
                alert.informativeText = L(@"Your installed fan helper is outdated and cannot control fans. Open Settings → Fan Control and click Update Fan Helper…");
                [alert addButtonWithTitle:L(@"OK")];
                [NSApp activateIgnoringOtherApps:YES];
                [alert runModal];
            });
        }
        return;
    }

    if (cfg.mode == FanControlModeAuto) {
        if (force) {
            [[HelperClient sharedClient] setFanIndex:cfg.fanIndex manualMode:NO targetRPM:0 completion:nil];
        }
        return;
    }

    double minRPM = 0, maxRPM = 10000;
    for (SMCFanInfo *f in snap.fans) {
        if (f.index == cfg.fanIndex) {
            minRPM = f.minRPM;
            maxRPM = f.maxRPM;
            break;
        }
    }

    double desired = cfg.fixedRPM;
    if (cfg.mode == FanControlModeSensorBased) {
        SensorEntry *entry = [snap sensorForRawKey:cfg.sensorKey];
        double temp = entry ? entry.celsius : (snap.cpuAverageCelsius ? snap.cpuAverageCelsius.doubleValue : 50.0);
        desired = FanlineComputeCurveRPM(temp, cfg.startTempCelsius, cfg.maxTempCelsius, minRPM, maxRPM);
    }

    desired = round(MAX(minRPM, MIN(maxRPM, desired)));
    NSNumber *prev = _lastSentRPM[@(cfg.fanIndex)];
    if (!force && prev && fabs(prev.doubleValue - desired) < 25.0) {
        return;
    }
    _lastSentRPM[@(cfg.fanIndex)] = @(desired);
    [[HelperClient sharedClient] setFanIndex:cfg.fanIndex manualMode:YES targetRPM:desired completion:nil];
}

@end
