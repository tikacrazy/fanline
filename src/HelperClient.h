#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, FanlineHelperStatus) {
    FanlineHelperStatusNotInstalled = 0,
    FanlineHelperStatusNeedsApproval,
    FanlineHelperStatusRunning,
    FanlineHelperStatusNeedsUpdate
};

extern NSString * const FanlineHelperStatusDidChangeNotification;

@interface HelperClient : NSObject

@property (nonatomic, assign, readonly) FanlineHelperStatus status;

+ (instancetype)sharedClient;

- (void)refreshStatusWithCompletion:(nullable void (^)(FanlineHelperStatus status))completion;
- (void)installHelperWithCompletion:(void (^)(BOOL ok, NSString * _Nullable errorMessage))completion;
- (void)uninstallHelperWithCompletion:(void (^)(BOOL ok, NSString * _Nullable errorMessage))completion;

- (void)setFanIndex:(NSInteger)index
         manualMode:(BOOL)manual
          targetRPM:(double)rpm
         completion:(nullable void (^)(BOOL ok, NSString * _Nullable errorMessage))completion;
- (void)resetAllFansWithCompletion:(nullable void (^)(BOOL ok))completion;

@end

NS_ASSUME_NONNULL_END
