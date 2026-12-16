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

/// Records that fanIndex is in manual mode.
void FanlineMarkFanManual(NSMutableIndexSet *manualFans, NSInteger fanIndex);

/// Removes fanIndex from manualFans and returns YES if no fans remain in manual mode
/// (meaning it is safe to clear the global Ftst key).
BOOL FanlineShouldClearGlobalTestKeyOnAuto(NSMutableIndexSet *manualFans, NSInteger fanIndex);

/// Pure helper version comparison: returns YES if helper did not respond or reportedVersion < expectedVersion.
BOOL FanlineHelperNeedsUpdate(NSInteger reportedVersion, NSInteger expectedVersion, BOOL responded);

NS_ASSUME_NONNULL_END
