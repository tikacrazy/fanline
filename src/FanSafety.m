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
