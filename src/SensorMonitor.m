#import "SensorMonitor.h"
#import "Prefs.h"

NSString * const FanlineSensorsDidUpdateNotification = @"FanlineSensorsDidUpdateNotification";

@implementation SensorSnapshot
- (nullable SensorEntry *)sensorForRawKey:(NSString *)rawKey {
    if (!rawKey) return nil;
    for (SensorEntry *e in self.sensors) {
        if ([e.rawKey isEqualToString:rawKey]) return e;
    }
    return nil;
}
@end

@implementation SensorMonitor {
    dispatch_queue_t _workQueue;
    NSTimer *_timer;
    SMCConnection *_smc;
    BOOL _running;
    BOOL _isSampling;
    NSUInteger _pollTick;
}

+ (instancetype)sharedMonitor {
    static SensorMonitor *sInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sInstance = [[SensorMonitor alloc] init];
    });
    return sInstance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _workQueue = dispatch_queue_create("io.github.tikacrazy.fanline.sensor", DISPATCH_QUEUE_SERIAL);
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onPrefsChanged:)
                                                     name:FanlinePrefsDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stop];
}

- (void)setFullScanEnabled:(BOOL)fullScanEnabled {
    if (_fullScanEnabled == fullScanEnabled) return;
    _fullScanEnabled = fullScanEnabled;
    if (fullScanEnabled && _running) {
        [self refreshNow];
    }
}

- (void)onPrefsChanged:(NSNotification *)note {
    if (_running) {
        [self scheduleTimer];
        [self refreshNow];
    }
}

- (void)start {
    if (_running) return;
    _running = YES;
    [self scheduleTimer];
    [self refreshNow];
}

- (void)stop {
    _running = NO;
    if (_timer) {
        [_timer invalidate];
        _timer = nil;
    }
    dispatch_async(_workQueue, ^{
        [self->_smc close];
        self->_smc = nil;
    });
}

- (void)scheduleTimer {
    if (_timer) {
        [_timer invalidate];
        _timer = nil;
    }
    NSTimeInterval interval = [FanlinePrefs pollIntervalSeconds];
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:YES block:^(NSTimer * _Nonnull timer) {
        [weakSelf refreshNow];
    }];
    _timer.tolerance = 0.5;
}

- (void)refreshNow {
    BOOL fullScan = _fullScanEnabled;
    NSMutableSet<NSString *> *wantedKeys = [self collectWantedSensorKeys];
    __weak typeof(self) weakSelf = self;
    dispatch_async(_workQueue, ^{
        [weakSelf sampleOnWorkQueueFullScan:fullScan wantedKeys:wantedKeys];
    });
}

- (NSMutableSet<NSString *> *)collectWantedSensorKeys {
    NSMutableSet<NSString *> *keys = [NSMutableSet set];
    NSString *menuKey = [FanlinePrefs menuSensorKey];
    if (menuKey.length > 0) {
        [keys addObject:menuKey];
    }

    NSDictionary *fanConfigs = [[NSUserDefaults standardUserDefaults] dictionaryForKey:FanlineFanConfigsKey];
    if ([fanConfigs isKindOfClass:[NSDictionary class]]) {
        for (NSString *fanId in fanConfigs) {
            NSDictionary *cfg = fanConfigs[fanId];
            if (![cfg isKindOfClass:[NSDictionary class]]) continue;
            NSInteger mode = [cfg[@"mode"] integerValue];
            if (mode == 2) { // Sensor-based
                NSString *sk = cfg[@"sensorKey"];
                if ([sk isKindOfClass:[NSString class]] && sk.length > 0) {
                    [keys addObject:sk];
                }
            }
        }
    }
    return keys;
}

- (void)sampleOnWorkQueueFullScan:(BOOL)fullScan wantedKeys:(NSSet<NSString *> *)wantedKeys {
    if (_isSampling) return;
    _isSampling = YES;

    if (!_smc) {
        _smc = [SMCConnection open];
    }

    NSArray<SMCFanInfo *> *fans = _smc ? [_smc readFans] : @[];
    NSArray<HIDSensorReading *> *hid = nil;
    NSArray<SMCReading *> *smcTemps = nil;

    if (fullScan) {
        hid = [HIDSensors readTemperatureSensors];
        smcTemps = _smc ? [_smc readTemperatureSensors] : @[];
    } else {
        // Read full CPU die group every ~10s for 100°C protection; in between only poll 2 representative CPU die sensors + wanted keys.
        NSTimeInterval interval = [FanlinePrefs pollIntervalSeconds];
        NSUInteger fullCPUEvery = (interval <= 1.5) ? 10 : ((interval >= 4.0) ? 2 : 5);
        BOOL includeFullCPU = ((_pollTick % fullCPUEvery) == 0);
        _pollTick++;

        NSMutableSet<NSString *> *hidNames = [wantedKeys mutableCopy];
        if (!includeFullCPU && ([hidNames containsObject:@"power_manager_die_average"] || hidNames.count == 0)) {
            [hidNames addObject:@"PMU tdie1"];
            [hidNames addObject:@"PMU tdie8"];
        }

        hid = [HIDSensors readTemperatureSensorsMatchingNames:hidNames includeCPUSensors:includeFullCPU];

        // Only read specific 4-char SMC keys if requested (plus Intel fallback if HID returned no sensors).
        NSMutableSet<NSString *> *smcKeys = [NSMutableSet set];
        for (NSString *k in wantedKeys) {
            if (k.length == 4) [smcKeys addObject:k];
        }
        if (hid.count == 0) {
            [smcKeys addObjectsFromArray:@[@"TC0P", @"TC0D", @"TC0E", @"TC0F"]];
        }
        smcTemps = (_smc && smcKeys.count > 0) ? [_smc readTemperatureSensorsForKeys:smcKeys] : @[];
    }

    NSArray<SensorEntry *> *entries = [SensorCatalog catalogFromHID:hid SMC:smcTemps];
    NSArray<SensorGroupSummary *> *groups = [SensorCatalog groupedSummariesFromEntries:entries];

    SensorSnapshot *snap = [[SensorSnapshot alloc] init];
    snap.fans = fans;
    snap.sensors = entries;
    snap.groups = groups;
    snap.cpuAverageCelsius = [SensorCatalog cpuAverageCelsiusFromEntries:entries];
    snap.cpuMaxCelsius = [SensorCatalog cpuMaxCelsiusFromEntries:entries];

    _isSampling = NO;

    dispatch_async(dispatch_get_main_queue(), ^{
        self->_latestSnapshot = snap;
        [[NSNotificationCenter defaultCenter] postNotificationName:FanlineSensorsDidUpdateNotification
                                                            object:self];
    });
}

@end
