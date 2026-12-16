#import "SensorCatalog.h"
#import "Localization.h"
#include <math.h>

@implementation SensorEntry
@end

@implementation SensorGroupSummary
@end

@implementation SensorCatalog

+ (SensorGroup)groupForRawName:(NSString *)rawName {
    if (!rawName || rawName.length == 0) return SensorGroupOther;
    NSString *lower = rawName.lowercaseString;

    // CPU sensors (Apple Silicon HID + SMC + Intel SMC)
    if ([lower containsString:@"tdie"] ||
        [lower containsString:@"pacc"] ||
        [lower containsString:@"eacc"] ||
        [lower containsString:@"cpu"] ||
        [lower isEqualToString:@"power_manager_die_average"] ||
        [lower hasPrefix:@"tc0"] || [lower hasPrefix:@"tc1"] || [lower hasPrefix:@"tc2"] ||
        [lower hasPrefix:@"tp0"] || [lower hasPrefix:@"tp1"]) {
        return SensorGroupCPU;
    }

    // GPU sensors
    if ([lower containsString:@"gpu"] ||
        [lower containsString:@"tg0"] ||
        [lower hasPrefix:@"tg"]) {
        return SensorGroupGPU;
    }

    // SSD / NAND sensors
    if ([lower containsString:@"nand"] ||
        [lower containsString:@"ssd"] ||
        [lower containsString:@"drive"] ||
        [lower hasPrefix:@"th0"]) {
        return SensorGroupSSD;
    }

    // Memory / DRAM sensors
    if ([lower containsString:@"dram"] ||
        [lower containsString:@"mem"] ||
        [lower hasPrefix:@"tm0"] || [lower hasPrefix:@"tm1"]) {
        return SensorGroupMemory;
    }

    // Battery sensors
    if ([lower containsString:@"battery"] ||
        [lower containsString:@"gas gauge"] ||
        [lower hasPrefix:@"tb0"] || [lower hasPrefix:@"tb1"] || [lower hasPrefix:@"tb2"]) {
        return SensorGroupBattery;
    }

    // Power / Charger / PMU
    if ([lower containsString:@"charger"] ||
        [lower containsString:@"power"] ||
        [lower containsString:@"pmu tp"] ||
        [lower containsString:@"vrm"] ||
        [lower containsString:@"dc in"] ||
        [lower containsString:@"dcin"] ||
        [lower hasPrefix:@"tv"] || [lower hasPrefix:@"tp"]) {
        return SensorGroupPower;
    }

    // Airflow / Ambient / Palm rest / Enclosure
    if ([lower containsString:@"airflow"] ||
        [lower containsString:@"ambient"] ||
        [lower containsString:@"intake"] ||
        [lower containsString:@"exhaust"] ||
        [lower hasPrefix:@"ta0"] || [lower hasPrefix:@"ta1"]) {
        return SensorGroupAirflow;
    }

    return SensorGroupOther;
}

+ (NSString *)friendlyNameForRawName:(NSString *)rawName {
    if (!rawName || rawName.length == 0) return @"";

    if ([rawName isEqualToString:@"power_manager_die_average"]) {
        return L(@"CPU Die Average");
    }
    if ([rawName isEqualToString:@"NAND CH0 temp"]) {
        return L(@"SSD (NAND CH0)");
    }
    if ([rawName isEqualToString:@"gas gauge battery"]) {
        return L(@"Battery");
    }

    // PMU tdie1, PMU tdie2...
    if ([rawName hasPrefix:@"PMU tdie"]) {
        NSString *suffix = [rawName substringFromIndex:8];
        return [NSString stringWithFormat:L(@"CPU Core %@"), suffix];
    }
    if ([rawName hasPrefix:@"PMU tdev"]) {
        NSString *suffix = [rawName substringFromIndex:8];
        return [NSString stringWithFormat:L(@"Device Sensor %@"), suffix];
    }
    if ([rawName hasPrefix:@"PMU TP"]) {
        NSString *suffix = [rawName substringFromIndex:6];
        return [NSString stringWithFormat:L(@"Power Rail %@"), suffix];
    }
    if ([rawName hasPrefix:@"SOC MTR Temp Sensor"]) {
        NSString *suffix = [rawName substringFromIndex:19];
        return [NSString stringWithFormat:L(@"SoC Sensor %@"), suffix];
    }
    if ([rawName hasPrefix:@"pACC MTR Temp Sensor"]) {
        NSString *suffix = [rawName substringFromIndex:20];
        return [NSString stringWithFormat:L(@"CPU Performance Core %@"), suffix];
    }
    if ([rawName hasPrefix:@"eACC MTR Temp Sensor"]) {
        NSString *suffix = [rawName substringFromIndex:20];
        return [NSString stringWithFormat:L(@"CPU Efficiency Core %@"), suffix];
    }
    if ([rawName hasPrefix:@"GPU MTR Temp Sensor"]) {
        NSString *suffix = [rawName substringFromIndex:19];
        return [NSString stringWithFormat:L(@"GPU Core %@"), suffix];
    }

    // Intel / standard SMC shortcuts
    if ([rawName isEqualToString:@"TC0P"]) return L(@"CPU Proximity");
    if ([rawName isEqualToString:@"TC0D"]) return L(@"CPU Die");
    if ([rawName isEqualToString:@"TC0E"] || [rawName isEqualToString:@"TC0F"]) return L(@"CPU PECI");
    if ([rawName isEqualToString:@"TG0P"]) return L(@"GPU Proximity");
    if ([rawName isEqualToString:@"TG0D"]) return L(@"GPU Die");
    if ([rawName isEqualToString:@"TM0P"]) return L(@"Memory Proximity");
    if ([rawName isEqualToString:@"TH0P"]) return L(@"SSD Proximity");
    if ([rawName isEqualToString:@"TA0P"]) return L(@"Ambient");
    if ([rawName isEqualToString:@"TB0T"]) return L(@"Battery");

    return rawName;
}

+ (NSString *)titleForGroup:(SensorGroup)group {
    switch (group) {
        case SensorGroupCPU:     return L(@"CPU");
        case SensorGroupGPU:     return L(@"GPU");
        case SensorGroupMemory:  return L(@"Memory");
        case SensorGroupSSD:     return L(@"SSD");
        case SensorGroupBattery: return L(@"Battery");
        case SensorGroupPower:   return L(@"Power");
        case SensorGroupAirflow: return L(@"Airflow");
        case SensorGroupOther:   return L(@"Other");
    }
}

+ (NSArray<SensorEntry *> *)catalogFromHID:(NSArray<HIDSensorReading *> *)hid
                                       SMC:(NSArray<SMCReading *> *)smc {
    NSMutableArray<SensorEntry *> *entries = [NSMutableArray array];
    NSMutableSet<NSString *> *seenKeys = [NSMutableSet set];

    double cpuDieSum = 0;
    NSInteger cpuDieCount = 0;
    double cpuAllSum = 0;
    NSInteger cpuAllCount = 0;

    for (HIDSensorReading *r in hid) {
        if (!r.name || !isfinite(r.temperature)) continue;
        // Deduplicate identical HID names by keeping the first or suffixing
        NSString *key = r.name;
        if ([seenKeys containsObject:key]) continue;
        [seenKeys addObject:key];

        SensorGroup grp = [self groupForRawName:r.name];
        SensorEntry *e = [[SensorEntry alloc] init];
        e.rawKey = r.name;
        e.displayName = [self friendlyNameForRawName:r.name];
        e.group = grp;
        e.celsius = r.temperature;
        [entries addObject:e];

        if ([r.name hasPrefix:@"PMU tdie"] || [r.name hasPrefix:@"pACC"] || [r.name hasPrefix:@"eACC"]) {
            cpuDieSum += r.temperature;
            cpuDieCount++;
        }
        if (grp == SensorGroupCPU) {
            cpuAllSum += r.temperature;
            cpuAllCount++;
        }
    }

    for (SMCReading *r in smc) {
        if (!r.key || !isfinite(r.value)) continue;
        if ([seenKeys containsObject:r.key]) continue;
        [seenKeys addObject:r.key];

        SensorGroup grp = [self groupForRawName:r.key];
        SensorEntry *e = [[SensorEntry alloc] init];
        e.rawKey = r.key;
        e.displayName = [self friendlyNameForRawName:r.key];
        e.group = grp;
        e.celsius = r.value;
        [entries addObject:e];

        if (grp == SensorGroupCPU) {
            cpuAllSum += r.value;
            cpuAllCount++;
        }
    }

    // Synthetic CPU average (matching Macs Fan Control's power_manager_die_average)
    if (![seenKeys containsObject:@"power_manager_die_average"] && (cpuDieCount > 0 || cpuAllCount > 0)) {
        double avg = (cpuDieCount > 0) ? (cpuDieSum / (double)cpuDieCount) : (cpuAllSum / (double)cpuAllCount);
        SensorEntry *avgEntry = [[SensorEntry alloc] init];
        avgEntry.rawKey = @"power_manager_die_average";
        avgEntry.displayName = L(@"CPU Die Average");
        avgEntry.group = SensorGroupCPU;
        avgEntry.celsius = avg;
        avgEntry.isAverage = YES;
        [entries insertObject:avgEntry atIndex:0];
    }

    return entries;
}

+ (nullable NSNumber *)cpuAverageCelsiusFromEntries:(NSArray<SensorEntry *> *)entries {
    for (SensorEntry *e in entries) {
        if ([e.rawKey isEqualToString:@"power_manager_die_average"]) {
            return @(e.celsius);
        }
    }
    double sum = 0;
    NSInteger count = 0;
    for (SensorEntry *e in entries) {
        if (e.group == SensorGroupCPU) {
            sum += e.celsius;
            count++;
        }
    }
    return (count > 0) ? @(sum / (double)count) : nil;
}

+ (nullable NSNumber *)cpuMaxCelsiusFromEntries:(NSArray<SensorEntry *> *)entries {
    double dieMax = -INFINITY;
    BOOL foundDie = NO;
    double groupMax = -INFINITY;
    BOOL foundGroup = NO;

    for (SensorEntry *e in entries) {
        if (e.group == SensorGroupCPU && !e.isAverage) {
            if ([e.rawKey hasPrefix:@"PMU tdie"] || [e.rawKey hasPrefix:@"pACC"] || [e.rawKey hasPrefix:@"eACC"]) {
                if (!foundDie || e.celsius > dieMax) {
                    dieMax = e.celsius;
                    foundDie = YES;
                }
            }
            if (!foundGroup || e.celsius > groupMax) {
                groupMax = e.celsius;
                foundGroup = YES;
            }
        }
    }
    if (foundDie) return @(dieMax);
    if (foundGroup) return @(groupMax);
    return [self cpuAverageCelsiusFromEntries:entries];
}

+ (NSArray<SensorGroupSummary *> *)groupedSummariesFromEntries:(NSArray<SensorEntry *> *)entries {
    NSMutableArray<SensorGroupSummary *> *groups = [NSMutableArray array];
    SensorGroup order[] = {
        SensorGroupCPU, SensorGroupGPU, SensorGroupMemory, SensorGroupSSD,
        SensorGroupBattery, SensorGroupPower, SensorGroupAirflow, SensorGroupOther
    };

    for (size_t i = 0; i < sizeof(order) / sizeof(order[0]); i++) {
        SensorGroup g = order[i];
        NSMutableArray<SensorEntry *> *list = [NSMutableArray array];
        for (SensorEntry *e in entries) {
            if (e.group == g) [list addObject:e];
        }
        if (list.count == 0) continue;

        SensorGroupSummary *sum = [[SensorGroupSummary alloc] init];
        sum.group = g;
        sum.title = [self titleForGroup:g];
        sum.sensors = list;

        if (g == SensorGroupCPU) {
            NSNumber *avg = [self cpuAverageCelsiusFromEntries:list];
            NSNumber *mx = [self cpuMaxCelsiusFromEntries:list];
            sum.representativeCelsius = avg ? avg.doubleValue : list.firstObject.celsius;
            sum.maxCelsius = mx ? mx.doubleValue : sum.representativeCelsius;
        } else {
            double total = 0;
            double mx = -INFINITY;
            for (SensorEntry *e in list) {
                total += e.celsius;
                if (e.celsius > mx) mx = e.celsius;
            }
            sum.representativeCelsius = total / (double)list.count;
            sum.maxCelsius = mx;
        }

        [groups addObject:sum];
    }

    return groups;
}

@end

double FanlineComputeSmoothedAverage(double fullAvg, double repAvgBaseline, double repAvgNow) {
    if (!isfinite(repAvgNow)) return isfinite(fullAvg) ? fullAvg : 0.0;
    if (!isfinite(fullAvg) || !isfinite(repAvgBaseline)) return repAvgNow;
    return fullAvg + (repAvgNow - repAvgBaseline);
}

double FanlineComputeSmoothedMax(double fullMax, double repMaxBaseline, double repMaxNow) {
    if (!isfinite(repMaxNow)) return isfinite(fullMax) ? fullMax : 0.0;
    if (!isfinite(fullMax) || !isfinite(repMaxBaseline)) return repMaxNow;
    double est = fullMax + (repMaxNow - repMaxBaseline);
    return (est < repMaxNow) ? repMaxNow : est;
}
