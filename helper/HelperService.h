#import <Foundation/Foundation.h>
#import "HelperProtocol.h"

NS_ASSUME_NONNULL_BEGIN

@interface HelperService : NSObject <NSXPCListenerDelegate, FanlineHelperProtocol>

- (void)start;
- (void)resetAllFans;

@end

NS_ASSUME_NONNULL_END
