#import <Foundation/Foundation.h>
#import "SMC.h"
#import "HIDSensors.h"
#import "SensorCatalog.h"

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        SMCConnection *smc = [SMCConnection open];
        if (!smc) {
            fprintf(stderr, "Failed to open AppleSMC connection.\n");
        }

        NSArray<SMCFanInfo *> *fans = smc ? [smc readFans] : @[];
        printf("=== FANS (%lu) ===\n", (unsigned long)fans.count);
        for (SMCFanInfo *f in fans) {
            printf("  [%ld] %-16s actual=%.0f RPM  min=%.0f  max=%.0f  target=%.0f  mode=%s\n",
                   (long)f.index,
                   f.name.UTF8String,
                   f.actualRPM,
                   f.minRPM,
                   f.maxRPM,
                   f.targetRPM,
                   f.isManual ? "Manual" : "Auto");
        }

        NSArray<HIDSensorReading *> *hid = [HIDSensors readTemperatureSensors];
        NSArray<SMCReading *> *smcTemps = smc ? [smc readTemperatureSensors] : @[];
        NSArray<SensorEntry *> *entries = [SensorCatalog catalogFromHID:hid SMC:smcTemps];
        NSArray<SensorGroupSummary *> *groups = [SensorCatalog groupedSummariesFromEntries:entries];

        NSNumber *cpuAvg = [SensorCatalog cpuAverageCelsiusFromEntries:entries];
        NSNumber *cpuMax = [SensorCatalog cpuMaxCelsiusFromEntries:entries];
        printf("\n=== SUMMARY ===\n");
        printf("  CPU Average: %s\n", cpuAvg ? [NSString stringWithFormat:@"%.1f °C", cpuAvg.doubleValue].UTF8String : "N/A");
        printf("  CPU Max:     %s\n", cpuMax ? [NSString stringWithFormat:@"%.1f °C", cpuMax.doubleValue].UTF8String : "N/A");
        for (SensorGroupSummary *g in groups) {
            printf("  %-10s %.1f °C (max %.1f °C, %lu sensors)\n",
                   g.title.UTF8String,
                   g.representativeCelsius,
                   g.maxCelsius,
                   (unsigned long)g.sensors.count);
        }

        printf("\n=== ALL SENSORS (%lu: HID=%lu, SMC=%lu) ===\n",
               (unsigned long)entries.count,
               (unsigned long)hid.count,
               (unsigned long)smcTemps.count);
        for (SensorEntry *e in entries) {
            printf("  [%-7s] %-30s (%-28s) = %.2f °C\n",
                   [SensorCatalog titleForGroup:e.group].UTF8String,
                   e.displayName.UTF8String,
                   e.rawKey.UTF8String,
                   e.celsius);
        }

        [smc close];
    }
    return 0;
}
