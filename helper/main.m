#import <Foundation/Foundation.h>
#import "HelperService.h"
#include <signal.h>
#include <stdlib.h>

static HelperService *sService = nil;

static dispatch_source_t CreateSignalSource(int sig) {
    signal(sig, SIG_IGN);
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, (uintptr_t)sig, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(src, ^{
        if (sService) {
            [sService resetAllFans];
        }
        exit(0);
    });
    dispatch_resume(src);
    return src;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        sService = [[HelperService alloc] init];
        [sService start];

        dispatch_source_t termSource = CreateSignalSource(SIGTERM);
        dispatch_source_t intSource = CreateSignalSource(SIGINT);
        (void)termSource;
        (void)intSource;

        [[NSRunLoop mainRunLoop] run];
    }
    return 0;
}
