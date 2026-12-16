#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Validates fan index and clamps target RPM to [minRPM, maxRPM].
/// Returns NO if the fan index is invalid or min/max bounds are invalid.
BOOL FanlineValidateAndClampFanRPM(NSInteger fanIndex,
                                   NSInteger fanCount,
                                   double minRPM,
                                   double maxRPM,
                                   double requestedRPM,
                                   double * _Nonnull outClampedRPM);

NS_ASSUME_NONNULL_END
