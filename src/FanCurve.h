#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Pure linear fan curve calculation.
/// - Below or at startTempCelsius -> minRPM
/// - Above or at maxTempCelsius -> maxRPM
/// - Between -> linear interpolation
/// - If startTempCelsius >= maxTempCelsius -> avoids division by zero (returns maxRPM if temp >= maxTempCelsius else minRPM)
double FanlineComputeCurveRPM(double tempCelsius,
                              double startTempCelsius,
                              double maxTempCelsius,
                              double minRPM,
                              double maxRPM);

NS_ASSUME_NONNULL_END
