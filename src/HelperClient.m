#import "HelperClient.h"
#import "HelperProtocol.h"
#import "FanSafety.h"
#import <ServiceManagement/ServiceManagement.h>

NSString * const FanlineHelperStatusDidChangeNotification = @"FanlineHelperStatusDidChangeNotification";

static NSString * const kHelperPlistName = @"io.github.tikacrazy.fanline.helper.plist";
static NSString * const kInstalledHelperPath = @"/Library/PrivilegedHelperTools/io.github.tikacrazy.fanline.helper";
static NSString * const kInstalledPlistPath = @"/Library/LaunchDaemons/io.github.tikacrazy.fanline.helper.plist";

@interface HelperClient ()
@property (nonatomic, assign, readwrite) FanlineHelperStatus status;
@property (nonatomic, strong, nullable) NSXPCConnection *connection;
@property (nonatomic, strong, nullable) NSTimer *heartbeatTimer;
@end

@implementation HelperClient

+ (instancetype)sharedClient {
    static HelperClient *sInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sInstance = [[HelperClient alloc] init];
    });
    return sInstance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _status = FanlineHelperStatusNotInstalled;
        [self refreshStatusWithCompletion:nil];
    }
    return self;
}

- (NSXPCConnection *)ensureConnection {
    if (_connection) return _connection;

    NSXPCConnection *conn = [[NSXPCConnection alloc] initWithMachServiceName:FANLINE_HELPER_MACH_SERVICE
                                                                     options:NSXPCConnectionPrivileged];
    conn.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(FanlineHelperProtocol)];

    __weak typeof(self) weakSelf = self;
    conn.invalidationHandler = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.connection = nil;
            [weakSelf stopHeartbeat];
        });
    };
    conn.interruptionHandler = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.connection = nil;
            [weakSelf stopHeartbeat];
        });
    };
    [conn resume];
    _connection = conn;
    [self startHeartbeat];
    return conn;
}

- (void)startHeartbeat {
    if (_heartbeatTimer) return;
    __weak typeof(self) weakSelf = self;
    _heartbeatTimer = [NSTimer scheduledTimerWithTimeInterval:4.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.connection) return;
        id<FanlineHelperProtocol> proxy = [strongSelf.connection remoteObjectProxyWithErrorHandler:^(NSError * _Nonnull error) {
            // Connection dropped; will reconnect on next command.
        }];
        [proxy heartbeatWithReply:^(BOOL ok) {}];
    }];
}

- (void)stopHeartbeat {
    if (_heartbeatTimer) {
        [_heartbeatTimer invalidate];
        _heartbeatTimer = nil;
    }
}

- (void)updateStatus:(FanlineHelperStatus)newStatus {
    if (_status != newStatus) {
        _status = newStatus;
        [[NSNotificationCenter defaultCenter] postNotificationName:FanlineHelperStatusDidChangeNotification object:self];
    }
}

- (void)refreshStatusWithCompletion:(nullable void (^)(FanlineHelperStatus))completion {
    BOOL privilegedExists = [[NSFileManager defaultManager] fileExistsAtPath:kInstalledHelperPath] &&
                            [[NSFileManager defaultManager] fileExistsAtPath:kInstalledPlistPath];

    SMAppService *svc = [SMAppService daemonServiceWithPlistName:kHelperPlistName];
    SMAppServiceStatus smStatus = svc.status;

    if (!privilegedExists && smStatus == SMAppServiceStatusNotRegistered) {
        [self updateStatus:FanlineHelperStatusNotInstalled];
        if (completion) completion(self.status);
        return;
    }
    if (!privilegedExists && smStatus == SMAppServiceStatusRequiresApproval) {
        [self updateStatus:FanlineHelperStatusNeedsApproval];
        if (completion) completion(self.status);
        return;
    }

    // Query helper version over XPC to verify it is alive and up to date.
    NSXPCConnection *conn = [[NSXPCConnection alloc] initWithMachServiceName:FANLINE_HELPER_MACH_SERVICE
                                                                     options:NSXPCConnectionPrivileged];
    conn.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(FanlineHelperProtocol)];
    [conn resume];

    __block BOOL completed = NO;
    id<FanlineHelperProtocol> proxy = [conn remoteObjectProxyWithErrorHandler:^(NSError * _Nonnull error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completed) return;
            completed = YES;
            [conn invalidate];
            [self updateStatus:privilegedExists ? FanlineHelperStatusNeedsUpdate : FanlineHelperStatusNotInstalled];
            if (completion) completion(self.status);
        });
    }];

    [proxy helperVersionWithReply:^(NSInteger version) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completed) return;
            completed = YES;
            [conn invalidate];
            if (FanlineHelperNeedsUpdate(version, FANLINE_HELPER_VERSION, YES)) {
                [self updateStatus:FanlineHelperStatusNeedsUpdate];
            } else {
                [self updateStatus:FanlineHelperStatusRunning];
            }
            if (completion) completion(self.status);
        });
    }];
}

- (void)installHelperWithCompletion:(void (^)(BOOL, NSString * _Nullable))completion {
    // 1. Try SMAppService first (per plan).
    SMAppService *svc = [SMAppService daemonServiceWithPlistName:kHelperPlistName];
    NSError *smErr = nil;
    if ([svc registerAndReturnError:&smErr]) {
        if (svc.status == SMAppServiceStatusEnabled) {
            [self refreshStatusWithCompletion:^(FanlineHelperStatus st) {
                if (completion) completion(st == FanlineHelperStatusRunning, nil);
            }];
            return;
        }
        if (svc.status == SMAppServiceStatusRequiresApproval) {
            // Let user know or fall through? Plan says if SMAppService requires approval or fails on ad-hoc, fallback to osascript.
            [svc unregisterAndReturnError:nil];
        }
    }

    // 2. Fallback: install into /Library/PrivilegedHelperTools via osascript admin prompt.
    NSString *bundledHelper = [[NSBundle mainBundle].bundlePath stringByAppendingPathComponent:@"Contents/Library/LaunchServices/io.github.tikacrazy.fanline.helper"];
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:bundledHelper]) {
        if (completion) completion(NO, @"Bundled helper binary not found.");
        return;
    }

    NSString *plistContent = [NSString stringWithFormat:
        @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
        "<plist version=\"1.0\">\n"
        "<dict>\n"
        "\t<key>Label</key>\n"
        "\t<string>%@</string>\n"
        "\t<key>MachServices</key>\n"
        "\t<dict>\n"
        "\t\t<key>%@</key>\n"
        "\t\t<true/>\n"
        "\t</dict>\n"
        "\t<key>Program</key>\n"
        "\t<string>%@</string>\n"
        "\t<key>RunAtLoad</key>\n"
        "\t<true/>\n"
        "\t<key>KeepAlive</key>\n"
        "\t<dict>\n"
        "\t\t<key>SuccessfulExit</key>\n"
        "\t\t<false/>\n"
        "\t</dict>\n"
        "</dict>\n"
        "</plist>\n",
        FANLINE_HELPER_MACH_SERVICE, FANLINE_HELPER_MACH_SERVICE, kInstalledHelperPath];

    NSString *tmpPlist = [NSTemporaryDirectory() stringByAppendingPathComponent:@"fanline_helper.plist"];
    [plistContent writeToFile:tmpPlist atomically:YES encoding:NSUTF8StringEncoding error:nil];

    NSString *shellCmd = [NSString stringWithFormat:
        @"launchctl bootout system/%@ 2>/dev/null || true; "
        "mkdir -p /Library/PrivilegedHelperTools /Library/LaunchDaemons && "
        "cp '%@' '%@' && "
        "chown root:wheel '%@' && chmod 755 '%@' && "
        "cp '%@' '%@' && "
        "chown root:wheel '%@' && chmod 644 '%@' && "
        "launchctl bootstrap system '%@'",
        FANLINE_HELPER_MACH_SERVICE,
        bundledHelper, kInstalledHelperPath,
        kInstalledHelperPath, kInstalledHelperPath,
        tmpPlist, kInstalledPlistPath,
        kInstalledPlistPath, kInstalledPlistPath,
        kInstalledPlistPath];

    NSString *escaped = [shellCmd stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
    NSString *appleScript = [NSString stringWithFormat:@"do shell script \"%@\" with administrator privileges", escaped];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSDictionary *errDict = nil;
        NSAppleScript *script = [[NSAppleScript alloc] initWithSource:appleScript];
        [script executeAndReturnError:&errDict];
        [[NSFileManager defaultManager] removeItemAtPath:tmpPlist error:nil];

        dispatch_async(dispatch_get_main_queue(), ^{
            if (errDict) {
                NSString *msg = errDict[NSAppleScriptErrorMessage] ?: @"Authorization failed or cancelled.";
                if (completion) completion(NO, msg);
                return;
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self refreshStatusWithCompletion:^(FanlineHelperStatus st) {
                    if (completion) completion(st == FanlineHelperStatusRunning, (st == FanlineHelperStatusRunning) ? nil : @"Helper did not respond after installation.");
                }];
            });
        });
    });
}

- (void)uninstallHelperWithCompletion:(void (^)(BOOL, NSString * _Nullable))completion {
    [self resetAllFansWithCompletion:nil];
    [_connection invalidate];
    _connection = nil;
    [self stopHeartbeat];

    SMAppService *svc = [SMAppService daemonServiceWithPlistName:kHelperPlistName];
    [svc unregisterAndReturnError:nil];

    BOOL privilegedExists = [[NSFileManager defaultManager] fileExistsAtPath:kInstalledHelperPath] ||
                            [[NSFileManager defaultManager] fileExistsAtPath:kInstalledPlistPath];
    if (!privilegedExists) {
        [self updateStatus:FanlineHelperStatusNotInstalled];
        if (completion) completion(YES, nil);
        return;
    }

    NSString *shellCmd = [NSString stringWithFormat:
        @"launchctl bootout system/%@ 2>/dev/null || true; "
        "rm -f '%@' '%@'",
        FANLINE_HELPER_MACH_SERVICE, kInstalledHelperPath, kInstalledPlistPath];

    NSString *escaped = [shellCmd stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
    NSString *appleScript = [NSString stringWithFormat:@"do shell script \"%@\" with administrator privileges", escaped];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSDictionary *errDict = nil;
        NSAppleScript *script = [[NSAppleScript alloc] initWithSource:appleScript];
        [script executeAndReturnError:&errDict];

        dispatch_async(dispatch_get_main_queue(), ^{
            if (errDict) {
                NSString *msg = errDict[NSAppleScriptErrorMessage] ?: @"Authorization failed or cancelled.";
                if (completion) completion(NO, msg);
                return;
            }
            [self updateStatus:FanlineHelperStatusNotInstalled];
            if (completion) completion(YES, nil);
        });
    });
}

- (void)setFanIndex:(NSInteger)index
         manualMode:(BOOL)manual
          targetRPM:(double)rpm
         completion:(nullable void (^)(BOOL, NSString * _Nullable))completion {
    NSXPCConnection *conn = [self ensureConnection];
    id<FanlineHelperProtocol> proxy = [conn remoteObjectProxyWithErrorHandler:^(NSError * _Nonnull error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(NO, error.localizedDescription);
        });
    }];
    [proxy setFanIndex:index manualMode:manual targetRPM:rpm reply:^(BOOL ok, NSString * _Nullable errorMessage) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(ok, errorMessage);
        });
    }];
}

- (void)resetAllFansWithCompletion:(nullable void (^)(BOOL))completion {
    if (_status != FanlineHelperStatusRunning && !_connection) {
        if (completion) completion(YES);
        return;
    }
    NSXPCConnection *conn = [self ensureConnection];
    id<FanlineHelperProtocol> proxy = [conn remoteObjectProxyWithErrorHandler:^(NSError * _Nonnull error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(NO);
        });
    }];
    [proxy resetAllFansWithReply:^(BOOL ok) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(ok);
        });
    }];
}

@end
