#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ConflictDetector : NSObject

/// Returns the display name of another running fan-control app if detected, otherwise nil.
+ (nullable NSString *)detectConflictingFanApp;

@end

NS_ASSUME_NONNULL_END
