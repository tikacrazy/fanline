#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#define FANLINE_HELPER_MACH_SERVICE @"io.github.tikacrazy.fanline.helper"
// Bump this version whenever helper/, SMC.m, FanSafety.m, or helper build flags change.
#define FANLINE_HELPER_VERSION 2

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
