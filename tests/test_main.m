#import <Foundation/Foundation.h>
#import "SMC.h"
#import "HIDSensors.h"
#import "SensorCatalog.h"
#import "FanSafety.h"
#import "FanCurve.h"
#import "FanController.h"
#include <math.h>
#include <assert.h>

static int sFailures = 0;

#define CHECK(cond, msg, ...) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL: " msg "\n", ##__VA_ARGS__); \
        sFailures++; \
    } \
} while (0)

#define CHECK_NEAR(actual, expected, eps, msg) \
    CHECK(fabs((actual) - (expected)) <= (eps), "%s: expected %.4f, got %.4f", (msg), (double)(expected), (double)(actual))

static void testSMCDecode(void) {
    double val = 0;

    // 1. flt (Apple Silicon little-endian float32) -> 1840.5f
    float f = 1840.5f;
    uint8_t fltBytes[4];
    memcpy(fltBytes, &f, 4);
    CHECK(SMCDecodeValue(fltBytes, 4, SMCFourCCFromString("flt "), &val), "decode flt");
    CHECK_NEAR(val, 1840.5, 0.01, "flt value");

    // 2. fpe2 (14.2 unsigned big-endian) -> 2000 RPM = 8000 = 0x1F40
    uint8_t fpe2Bytes[2] = {0x1F, 0x40};
    CHECK(SMCDecodeValue(fpe2Bytes, 2, SMCFourCCFromString("fpe2"), &val), "decode fpe2");
    CHECK_NEAR(val, 2000.0, 0.01, "fpe2 value");

    // 3. sp78 (8.8 signed big-endian) -> 52.5°C = 0x3480, -10.25°C = 0xF5C0
    uint8_t sp78Pos[2] = {0x34, 0x80};
    CHECK(SMCDecodeValue(sp78Pos, 2, SMCFourCCFromString("sp78"), &val), "decode sp78 pos");
    CHECK_NEAR(val, 52.5, 0.01, "sp78 pos value");

    uint8_t sp78Neg[2] = {0xF5, 0xC0};
    CHECK(SMCDecodeValue(sp78Neg, 2, SMCFourCCFromString("sp78"), &val), "decode sp78 neg");
    CHECK_NEAR(val, -10.25, 0.01, "sp78 neg value");

    // 4. ui8 -> 1
    uint8_t ui8Bytes[1] = {42};
    CHECK(SMCDecodeValue(ui8Bytes, 1, SMCFourCCFromString("ui8 "), &val), "decode ui8");
    CHECK_NEAR(val, 42.0, 0.001, "ui8 value");

    // 5. ui16 -> 0x0102 = 258
    uint8_t ui16Bytes[2] = {0x01, 0x02};
    CHECK(SMCDecodeValue(ui16Bytes, 2, SMCFourCCFromString("ui16"), &val), "decode ui16");
    CHECK_NEAR(val, 258.0, 0.001, "ui16 value");

    // 6. si16 -> -500 = 0xFE0C
    uint8_t si16Bytes[2] = {0xFE, 0x0C};
    CHECK(SMCDecodeValue(si16Bytes, 2, SMCFourCCFromString("si16"), &val), "decode si16");
    CHECK_NEAR(val, -500.0, 0.001, "si16 value");

    // 7. Unknown type must fail gracefully without crashing
    uint8_t unkBytes[4] = {1, 2, 3, 4};
    CHECK(!SMCDecodeValue(unkBytes, 4, SMCFourCCFromString("zzzz"), &val), "unknown type rejected");
}

static void testSensorCatalog(void) {
    CHECK([SensorCatalog groupForRawName:@"PMU tdie1"] == SensorGroupCPU, "PMU tdie1 -> CPU");
    CHECK([SensorCatalog groupForRawName:@"NAND CH0 temp"] == SensorGroupSSD, "NAND CH0 -> SSD");
    CHECK([SensorCatalog groupForRawName:@"GPU MTR Temp Sensor1"] == SensorGroupGPU, "GPU MTR -> GPU");
    CHECK([SensorCatalog groupForRawName:@"gas gauge battery"] == SensorGroupBattery, "gas gauge -> Battery");
    CHECK([SensorCatalog groupForRawName:@"WeirdCustomSensor"] == SensorGroupOther, "Unknown -> Other");

    HIDSensorReading *h1 = [[HIDSensorReading alloc] init];
    h1.name = @"PMU tdie1";
    h1.temperature = 50.0;
    HIDSensorReading *h2 = [[HIDSensorReading alloc] init];
    h2.name = @"PMU tdie2";
    h2.temperature = 54.0;
    HIDSensorReading *hUnknown = [[HIDSensorReading alloc] init];
    hUnknown.name = @"UnknownSensorX";
    hUnknown.temperature = 38.0;

    NSArray<SensorEntry *> *entries = [SensorCatalog catalogFromHID:@[h1, h2, hUnknown] SMC:@[]];
    NSNumber *avg = [SensorCatalog cpuAverageCelsiusFromEntries:entries];
    CHECK(avg != nil, "CPU average exists");
    if (avg) CHECK_NEAR(avg.doubleValue, 52.0, 0.01, "CPU average 52.0");

    BOOL foundUnknown = NO;
    for (SensorEntry *e in entries) {
        if ([e.rawKey isEqualToString:@"UnknownSensorX"]) foundUnknown = YES;
    }
    CHECK(foundUnknown, "Unknown sensor preserved in catalog");

    // Smoothed CPU average & max across alternating full & representative scans:
    // Full scan: fullAvg=48.6, repAvg=50.0, fullMax=51.0, repMax=50.5
    double fullAvg = 48.6, repBaseAvg = 50.0;
    double fullMax = 51.0, repBaseMax = 50.5;
    // Constant temp -> no jump between full and rep scans
    CHECK_NEAR(FanlineComputeSmoothedAverage(fullAvg, repBaseAvg, 50.0), 48.6, 0.001, "smoothed avg constant");
    CHECK_NEAR(FanlineComputeSmoothedMax(fullMax, repBaseMax, 50.5), 51.0, 0.001, "smoothed max constant");
    // Steady +1.0C rise -> +1.0C rise, no jump
    CHECK_NEAR(FanlineComputeSmoothedAverage(fullAvg, repBaseAvg, 51.0), 49.6, 0.001, "smoothed avg steady +1C");
    CHECK_NEAR(FanlineComputeSmoothedAverage(fullAvg, repBaseAvg, 52.0), 50.6, 0.001, "smoothed avg steady +2C");
    // Max never drops below current representative max
    CHECK_NEAR(FanlineComputeSmoothedMax(49.0, 50.0, 52.0), 52.0, 0.001, "smoothed max >= repMaxNow");
}

static void testHelperSafetyClamp(void) {
    double outRPM = 0;

    // Below min -> clamped to min
    CHECK(FanlineValidateAndClampFanRPM(0, 1, 1000.0, 4900.0, 200.0, &outRPM), "clamp below min valid");
    CHECK_NEAR(outRPM, 1000.0, 0.001, "clamp below min -> 1000");

    // Above max -> clamped to max
    CHECK(FanlineValidateAndClampFanRPM(0, 1, 1000.0, 4900.0, 99999.0, &outRPM), "clamp above max valid");
    CHECK_NEAR(outRPM, 4900.0, 0.001, "clamp above max -> 4900");

    // In range -> preserved
    CHECK(FanlineValidateAndClampFanRPM(0, 1, 1000.0, 4900.0, 2500.0, &outRPM), "in range valid");
    CHECK_NEAR(outRPM, 2500.0, 0.001, "in range -> 2500");

    // Out-of-bounds fan index -> rejected
    CHECK(!FanlineValidateAndClampFanRPM(-1, 1, 1000.0, 4900.0, 2000.0, &outRPM), "negative fan index rejected");
    CHECK(!FanlineValidateAndClampFanRPM(1, 1, 1000.0, 4900.0, 2000.0, &outRPM), "fan index >= count rejected");
    CHECK(!FanlineValidateAndClampFanRPM(0, 0, 1000.0, 4900.0, 2000.0, &outRPM), "zero fan count rejected");

    // Multi-fan Ftst tracking:
    // 1. Both fan 0 and fan 1 in manual mode
    NSMutableIndexSet *manualFans = [NSMutableIndexSet indexSet];
    FanlineMarkFanManual(manualFans, 0);
    FanlineMarkFanManual(manualFans, 1);
    CHECK(manualFans.count == 2, "2 fans in manual mode");

    // 2. Fan 0 -> Auto: fan 1 still manual, do NOT clear Ftst yet
    CHECK(!FanlineShouldClearGlobalTestKeyOnAuto(manualFans, 0), "fan 0 auto -> keep Ftst while fan 1 is manual");
    CHECK([manualFans containsIndex:1] && manualFans.count == 1, "fan 1 remains manual");

    // 3. Fan 1 -> Auto: last manual fan cleared, NOW clear Ftst
    CHECK(FanlineShouldClearGlobalTestKeyOnAuto(manualFans, 1), "fan 1 auto -> clear Ftst when empty");
    CHECK(manualFans.count == 0, "manual fan set is empty");

    // Helper version check:
    CHECK(FanlineHelperNeedsUpdate(1, 2, YES), "helper version 1 < 2 needs update");
    CHECK(!FanlineHelperNeedsUpdate(2, 2, YES), "helper version 2 == 2 is up to date");
    CHECK(FanlineHelperNeedsUpdate(0, 2, NO), "unresponsive helper needs update");
}

static void testFanCurve(void) {
    // Below start -> minRPM
    CHECK_NEAR(FanlineComputeCurveRPM(40.0, 50.0, 90.0, 1000.0, 4900.0), 1000.0, 0.01, "curve below start");
    // At start -> minRPM
    CHECK_NEAR(FanlineComputeCurveRPM(50.0, 50.0, 90.0, 1000.0, 4900.0), 1000.0, 0.01, "curve at start");
    // Midpoint (70 is halfway between 50 and 90) -> 2950 RPM
    CHECK_NEAR(FanlineComputeCurveRPM(70.0, 50.0, 90.0, 1000.0, 4900.0), 2950.0, 0.01, "curve midpoint");
    // Above max -> maxRPM
    CHECK_NEAR(FanlineComputeCurveRPM(98.0, 50.0, 90.0, 1000.0, 4900.0), 4900.0, 0.01, "curve above max");
    // Inverted / equal thresholds (start >= max) must not divide by zero
    CHECK_NEAR(FanlineComputeCurveRPM(75.0, 80.0, 80.0, 1000.0, 4900.0), 1000.0, 0.01, "curve start==max below");
    CHECK_NEAR(FanlineComputeCurveRPM(85.0, 90.0, 80.0, 1000.0, 4900.0), 4900.0, 0.01, "curve start>max above");
}

static void testThermalProtection(void) {
    FanController *fc = [[FanController alloc] init];
    FanConfig *cfg = [fc configForFanIndex:0 defaultMinRPM:1000.0 maxRPM:4900.0];
    cfg.mode = FanControlModeFixed;
    cfg.fixedRPM = 3000.0;

    // Sequence of temperatures: 75°C -> 92°C -> 100.5°C
    CHECK(![fc evaluateThermalProtectionWithCPUMax:75.0], "75°C should not trip protection");
    CHECK(cfg.mode == FanControlModeFixed, "still fixed at 75°C");

    CHECK(![fc evaluateThermalProtectionWithCPUMax:92.0], "92°C should not trip protection");
    CHECK(cfg.mode == FanControlModeFixed, "still fixed at 92°C");

    CHECK([fc evaluateThermalProtectionWithCPUMax:100.5], "100.5°C must trip protection");
    CHECK(cfg.mode == FanControlModeAuto, "fan returned to Auto after >=100°C");
}

static void testHardwareProbe(void) {
    SMCConnection *smc = [SMCConnection open];
    CHECK(smc != nil, "AppleSMC open");
    if (smc) {
        NSInteger fNum = [smc fanCount];
        NSArray<SMCFanInfo *> *fans = [smc readFans];
        CHECK((NSInteger)fans.count == fNum, "fans.count == FNum");
        [smc close];
    }

    NSArray<HIDSensorReading *> *hid = [HIDSensors readTemperatureSensors];
    NSArray<SensorEntry *> *entries = [SensorCatalog catalogFromHID:hid SMC:@[]];
    NSNumber *cpuAvg = [SensorCatalog cpuAverageCelsiusFromEntries:entries];
    CHECK(cpuAvg != nil, "At least 1 CPU temperature available on Mac");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        BOOL unitOnly = (argc > 1 && strcmp(argv[1], "--unit-only") == 0);
        testSMCDecode();
        testSensorCatalog();
        testHelperSafetyClamp();
        testFanCurve();
        testThermalProtection();
        if (!unitOnly) {
            testHardwareProbe();
        }

        if (sFailures == 0) {
            printf("✅ All F1 tests passed.\n");
            return 0;
        } else {
            fprintf(stderr, "❌ %d test(s) failed.\n", sFailures);
            return 1;
        }
    }
}
