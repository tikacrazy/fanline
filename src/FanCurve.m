#import "FanCurve.h"
#include <math.h>

double FanlineComputeCurveRPM(double tempCelsius,
                              double startTempCelsius,
                              double maxTempCelsius,
                              double minRPM,
                              double maxRPM) {
    if (!isfinite(minRPM) || !isfinite(maxRPM) || maxRPM < minRPM) {
        return isfinite(minRPM) ? minRPM : 0.0;
    }
    if (!isfinite(tempCelsius) || !isfinite(startTempCelsius) || !isfinite(maxTempCelsius)) {
        return minRPM;
    }
    if (startTempCelsius >= maxTempCelsius) {
        return (tempCelsius >= maxTempCelsius) ? maxRPM : minRPM;
    }
    if (tempCelsius <= startTempCelsius) {
        return minRPM;
    }
    if (tempCelsius >= maxTempCelsius) {
        return maxRPM;
    }
    double ratio = (tempCelsius - startTempCelsius) / (maxTempCelsius - startTempCelsius);
    return minRPM + (maxRPM - minRPM) * ratio;
}
