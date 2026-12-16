#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#define FANLINE_HELPER_MACH_SERVICE @"io.github.tikacrazy.fanline.helper"
#define FANLINE_HELPER_VERSION 1

@protocol FanlineHelperProtocol <NSObject>

- (void)helperVersionWithReply:(void (^)(NSInteger version))reply;
- (void)setFanIndex:(NSInteger)index
         manualMode:(BOOL)manual
          targetRPM:(double)rpm
              reply:(void (^)(BOOL ok, NSString * _Nullable errorMessage))reply;
- (void)resetAllFansWithReply:(void (^)(BOOL ok))reply;
- (void)heartbeatWithReply:(void (^)(BOOL ok))reply;

@end

NS_ASSUME_NONNULL_END
