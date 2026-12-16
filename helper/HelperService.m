#define FANLINE_ENABLE_SMC_WRITE 1
#import "HelperService.h"
#import "SMC.h"
#import "FanSafety.h"
#import <IOKit/pwr_mgt/IOPMLib.h>
#import <IOKit/IOMessage.h>

@interface HelperService ()
@property (nonatomic, strong) NSXPCListener *listener;
@property (nonatomic, strong) SMCConnection *smc;
@property (nonatomic, strong) NSTimer *watchdogTimer;
@property (nonatomic, assign) NSTimeInterval lastHeartbeat;
@property (nonatomic, strong) NSMutableIndexSet *manualFanIndices;
@property (nonatomic, assign) NSInteger activeConnections;
@end

static io_connect_t sRootPort = 0;
static IONotificationPortRef sNotifyPort = NULL;
static io_object_t sNotifier = 0;
static HelperService *sSharedService = nil;

static void PowerCallback(void *refCon, io_service_t service, natural_t messageType, void *messageArgument) {
    switch (messageType) {
        case kIOMessageSystemWillSleep:
            [sSharedService resetAllFans];
            IOAllowPowerChange(sRootPort, (long)messageArgument);
            break;
        case kIOMessageCanSystemSleep:
            IOAllowPowerChange(sRootPort, (long)messageArgument);
            break;
        case kIOMessageSystemWillPowerOff:
            [sSharedService resetAllFans];
            break;
        default:
            break;
    }
}

@implementation HelperService

- (instancetype)init {
    self = [super init];
    if (self) {
        sSharedService = self;
        _smc = [SMCConnection open];
        _lastHeartbeat = [NSDate timeIntervalSinceReferenceDate];
        _manualFanIndices = [NSMutableIndexSet indexSet];
    }
    return self;
}

- (BOOL)anyManualActive {
    return self.manualFanIndices.count > 0;
}

- (void)start {
    // Always reset all fans to Auto on helper startup (RunAtLoad safety).
    [self resetAllFans];

    // Register for system sleep / power off notifications.
    sRootPort = IORegisterForSystemPower(NULL, &sNotifyPort, PowerCallback, &sNotifier);
    if (sNotifyPort) {
        CFRunLoopAddSource(CFRunLoopGetMain(),
                           IONotificationPortGetRunLoopSource(sNotifyPort),
                           kCFRunLoopCommonModes);
    }

    // Watchdog timer: reset fans if heartbeat stops for > 10s while manual mode is active.
    __weak typeof(self) weakSelf = self;
    _watchdogTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.anyManualActive) return;
        NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - strongSelf.lastHeartbeat;
        if (elapsed > 10.0) {
            [strongSelf resetAllFans];
        }
    }];

    _listener = [[NSXPCListener alloc] initWithMachServiceName:FANLINE_HELPER_MACH_SERVICE];
    _listener.delegate = self;
    [_listener resume];
}

- (void)resetAllFans {
    if (!_smc) _smc = [SMCConnection open];
    if (!_smc) return;

    NSInteger count = [_smc fanCount];
    for (NSInteger i = 0; i < count; i++) {
        [_smc writeDouble:0.0 forKey:[NSString stringWithFormat:@"F%ldMd", (long)i]];
    }
    // Clear Ftst if present on Apple Silicon.
    [_smc writeDouble:0.0 forKey:@"Ftst"];
    [self.manualFanIndices removeAllIndexes];
}

#pragma mark - NSXPCListenerDelegate

- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)newConnection {
    if (@available(macOS 13.0, *)) {
        [newConnection setCodeSigningRequirement:@"identifier \"io.github.tikacrazy.fanline\""];
    }

    newConnection.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(FanlineHelperProtocol)];
    newConnection.exportedObject = self;

    __weak typeof(self) weakSelf = self;
    newConnection.invalidationHandler = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.activeConnections = MAX(0, strongSelf.activeConnections - 1);
            if (strongSelf.activeConnections == 0) {
                [strongSelf resetAllFans];
            }
        });
    };
    newConnection.interruptionHandler = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf resetAllFans];
        });
    };

    dispatch_async(dispatch_get_main_queue(), ^{
        self.activeConnections += 1;
        self.lastHeartbeat = [NSDate timeIntervalSinceReferenceDate];
    });

    [newConnection resume];
    return YES;
}

#pragma mark - FanlineHelperProtocol

- (void)helperVersionWithReply:(void (^)(NSInteger))reply {
    if (reply) reply(FANLINE_HELPER_VERSION);
}

- (void)heartbeatWithReply:(void (^)(BOOL))reply {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.lastHeartbeat = [NSDate timeIntervalSinceReferenceDate];
        if (reply) reply(YES);
    });
}

- (void)resetAllFansWithReply:(void (^)(BOOL))reply {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self resetAllFans];
        if (reply) reply(YES);
    });
}

- (void)setFanIndex:(NSInteger)index
         manualMode:(BOOL)manual
          targetRPM:(double)rpm
              reply:(void (^)(BOOL, NSString * _Nullable))reply {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.smc) self.smc = [SMCConnection open];
        if (!self.smc) {
            if (reply) reply(NO, @"Unable to open AppleSMC.");
            return;
        }

        self.lastHeartbeat = [NSDate timeIntervalSinceReferenceDate];

        NSInteger fanCount = [self.smc fanCount];
        double minRPM = 0, maxRPM = 0;
        NSString *mnKey = [NSString stringWithFormat:@"F%ldMn", (long)index];
        NSString *mxKey = [NSString stringWithFormat:@"F%ldMx", (long)index];
        if (![self.smc readDoubleForKey:mnKey value:&minRPM] ||
            ![self.smc readDoubleForKey:mxKey value:&maxRPM]) {
            if (reply) reply(NO, @"Invalid fan index or unable to read fan bounds.");
            return;
        }

        double clampedRPM = minRPM;
        if (!FanlineValidateAndClampFanRPM(index, fanCount, minRPM, maxRPM, rpm, &clampedRPM)) {
            if (reply) reply(NO, @"Fan index out of range.");
            return;
        }

        NSString *mdKey = [NSString stringWithFormat:@"F%ldMd", (long)index];
        NSString *tgKey = [NSString stringWithFormat:@"F%ldTg", (long)index];

        if (!manual) {
            BOOL ok = [self.smc writeDouble:0.0 forKey:mdKey];
            if (FanlineShouldClearGlobalTestKeyOnAuto(self.manualFanIndices, index)) {
                [self.smc writeDouble:0.0 forKey:@"Ftst"];
            }
            if (reply) reply(ok, ok ? nil : @"Failed to reset fan mode.");
            return;
        }

        // Apple Silicon may require Ftst = 1 before manual F<n>Md / F<n>Tg writes.
        double ftstVal = 0;
        if ([self.smc readDoubleForKey:@"Ftst" value:&ftstVal]) {
            [self.smc writeDouble:1.0 forKey:@"Ftst"];
        }

        BOOL okMd = [self.smc writeDouble:1.0 forKey:mdKey];
        BOOL okTg = [self.smc writeDouble:clampedRPM forKey:tgKey];
        if (okMd && okTg) {
            FanlineMarkFanManual(self.manualFanIndices, index);
            if (reply) reply(YES, nil);
        } else {
            if (reply) reply(NO, @"Failed to write fan target RPM to SMC.");
        }
    });
}

@end
