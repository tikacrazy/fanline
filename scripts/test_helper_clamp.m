#import <Foundation/Foundation.h>
#import "HelperProtocol.h"

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        double requestedRPM = (argc > 1) ? atof(argv[1]) : 99999.0;
        NSInteger fanIndex = (argc > 2) ? atoi(argv[2]) : 0;

        NSXPCConnection *conn = [[NSXPCConnection alloc] initWithMachServiceName:FANLINE_HELPER_MACH_SERVICE
                                                                         options:NSXPCConnectionPrivileged];
        conn.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(FanlineHelperProtocol)];
        [conn resume];

        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        id<FanlineHelperProtocol> proxy = [conn remoteObjectProxyWithErrorHandler:^(NSError * _Nonnull error) {
            fprintf(stderr, "XPC error: %s\n", error.localizedDescription.UTF8String);
            dispatch_semaphore_signal(sem);
        }];

        printf("Sending setFanIndex:%ld manualMode:YES targetRPM:%.0f\n", (long)fanIndex, requestedRPM);
        [proxy setFanIndex:fanIndex manualMode:YES targetRPM:requestedRPM reply:^(BOOL ok, NSString * _Nullable errorMessage) {
            printf("Reply: ok=%s msg=%s\n", ok ? "YES" : "NO", errorMessage ? errorMessage.UTF8String : "(none)");
            dispatch_semaphore_signal(sem);
        }];
        dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));

        // Reset back to Auto immediately
        [proxy resetAllFansWithReply:^(BOOL ok) {
            printf("Reset all fans: %s\n", ok ? "YES" : "NO");
            dispatch_semaphore_signal(sem);
        }];
        dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
        [conn invalidate];
    }
    return 0;
}
