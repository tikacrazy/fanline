#import <Foundation/Foundation.h>
#import "HelperService.h"
#include <signal.h>

static HelperService *sService = nil;

static void HandleSignal(int sig) {
    if (sService) {
        [sService resetAllFans];
    }
    _exit(0);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        signal(SIGTERM, HandleSignal);
        signal(SIGINT, HandleSignal);

        sService = [[HelperService alloc] init];
        [sService start];

        [[NSRunLoop mainRunLoop] run];
    }
    return 0;
}
