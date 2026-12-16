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
    dispatch_source_t _timer;
    SMCConnection *_smc;
    BOOL _running;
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
        dispatch_source_cancel(_timer);
        _timer = nil;
    }
    dispatch_async(_workQueue, ^{
        [self->_smc close];
        self->_smc = nil;
    });
}

- (void)scheduleTimer {
    if (_timer) {
        dispatch_source_cancel(_timer);
        _timer = nil;
    }
    NSTimeInterval interval = [FanlinePrefs pollIntervalSeconds];
    uint64_t ns = (uint64_t)(interval * NSEC_PER_SEC);
    uint64_t leeway = (uint64_t)(0.2 * NSEC_PER_SEC);

    _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _workQueue);
    dispatch_source_set_timer(_timer, dispatch_time(DISPATCH_TIME_NOW, ns), ns, leeway);
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(_timer, ^{
        [weakSelf sampleOnWorkQueue];
    });
    dispatch_resume(_timer);
}

- (void)refreshNow {
    __weak typeof(self) weakSelf = self;
    dispatch_async(_workQueue, ^{
        [weakSelf sampleOnWorkQueue];
    });
}

- (void)sampleOnWorkQueue {
    if (!_smc) {
        _smc = [SMCConnection open];
    }

    NSArray<SMCFanInfo *> *fans = _smc ? [_smc readFans] : @[];
    NSArray<HIDSensorReading *> *hid = [HIDSensors readTemperatureSensors];
    NSArray<SMCReading *> *smcTemps = _smc ? [_smc readTemperatureSensors] : @[];
    NSArray<SensorEntry *> *entries = [SensorCatalog catalogFromHID:hid SMC:smcTemps];
    NSArray<SensorGroupSummary *> *groups = [SensorCatalog groupedSummariesFromEntries:entries];

    SensorSnapshot *snap = [[SensorSnapshot alloc] init];
    snap.fans = fans;
    snap.sensors = entries;
    snap.groups = groups;
    snap.cpuAverageCelsius = [SensorCatalog cpuAverageCelsiusFromEntries:entries];
    snap.cpuMaxCelsius = [SensorCatalog cpuMaxCelsiusFromEntries:entries];

    dispatch_async(dispatch_get_main_queue(), ^{
        self->_latestSnapshot = snap;
        [[NSNotificationCenter defaultCenter] postNotificationName:FanlineSensorsDidUpdateNotification
                                                            object:self];
    });
}

@end
