#import "FanSafety.h"
#include <math.h>

BOOL FanlineValidateAndClampFanRPM(NSInteger fanIndex,
                                   NSInteger fanCount,
                                   double minRPM,
                                   double maxRPM,
                                   double requestedRPM,
                                   double * _Nonnull outClampedRPM) {
    if (fanCount <= 0 || fanIndex < 0 || fanIndex >= fanCount) {
        return NO;
    }
    if (!isfinite(minRPM) || !isfinite(maxRPM) || maxRPM < minRPM || minRPM < 0) {
        return NO;
    }
    if (!isfinite(requestedRPM)) {
        *outClampedRPM = minRPM;
        return YES;
    }
    double clamped = requestedRPM;
    if (clamped < minRPM) clamped = minRPM;
    if (clamped > maxRPM) clamped = maxRPM;
    *outClampedRPM = clamped;
    return YES;
}

void FanlineMarkFanManual(NSMutableIndexSet *manualFans, NSInteger fanIndex) {
    if (!manualFans || fanIndex < 0) return;
    [manualFans addIndex:(NSUInteger)fanIndex];
}

BOOL FanlineShouldClearGlobalTestKeyOnAuto(NSMutableIndexSet *manualFans, NSInteger fanIndex) {
    if (!manualFans) return YES;
    if (fanIndex >= 0) {
        [manualFans removeIndex:(NSUInteger)fanIndex];
    }
    return (manualFans.count == 0);
}

BOOL FanlineHelperNeedsUpdate(NSInteger reportedVersion, NSInteger expectedVersion, BOOL responded) {
    if (!responded) return YES;
    return (reportedVersion < expectedVersion);
}
