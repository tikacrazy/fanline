# Changelog

All notable changes to Fanline will be documented in this file.

## [1.0.3] - 2026-12-16

### Fixed
- Smoothed CPU average and max temperature estimates between 10-second full CPU sweeps using offset tracking from representative sensors (`PMU tdie1`, `PMU tdie8`), eliminating 1–2°C jumps every 10 seconds.

### Added
- Added `.github/workflows/build.yml` CI workflow (`make dist` + `make test-unit`) and `docs/screenshot.png` for the project page.

## [1.0.2] - 2026-12-16

### Fixed
- Bumped `FANLINE_HELPER_VERSION` to `2` so users upgrading from 1.0.0 (whose helper lacked `FANLINE_ENABLE_SMC_WRITE`) are prompted to update the fan helper and kept in read-only mode until updated.
- Added a build-time symbol check in `build.sh` to ensure `FanlineHelper` always includes SMC write support.
- Automatically reset fans to Automatic mode when a conflicting fan control app launches.

### Changed
- Reduced idle CPU usage (popover closed, 2s polling) to **0.40%–0.43%** (`0.24s–0.26s` CPU per 60s across 3 runs on Mac mini M4) by caching SMC fan metadata, sampling only 2 representative CPU die sensors between 10s full-CPU sweeps, caching filtered HID service lists, and skipping redundant menu bar title redraws.

## [1.0.1] - 2026-12-16

### Fixed
- Multi-fan tracking in `FanlineHelper` (`NSMutableIndexSet`) so returning one fan to Automatic does not clear `Ftst` or stop heartbeat protection for other manual fans.
- Safe `SIGTERM`/`SIGINT` handling in `FanlineHelper` using GCD `dispatch_source` instead of calling Objective-C inside a POSIX signal handler.
- Compiled `SMC.m` with `FANLINE_ENABLE_SMC_WRITE=1` in `FanlineHelper` so privileged fan control works on Apple Silicon (verified on Mac mini M4).

### Changed
- Reduced idle background CPU usage from ~1% to ~0.8% (`0.47s` CPU per 60s) by polling only required sensors when closed and adding `0.5s` `NSTimer` tolerance.

## [1.0.0] - 2026-12-16

### Added
- Menu bar temperature & fan RPM monitor with three display styles (temperature only, temperature + RPM, two small lines) and customizable warning colors (orange/red thresholds).
- Popover showing live fan RPM, min/max range, and grouped temperature sensors (CPU average & max, GPU, Memory, SSD, Battery, Power, Airflow) with expandable sensor details.
- Optional privileged fan helper (`FanlineHelper`) over XPC supporting Automatic, Fixed RPM, and Sensor-based linear curve modes.
- Safety protections: hardware min/max RPM clamping inside the helper, 100°C CPU thermal protection reset, automatic reset to macOS Automatic mode on quit/crash/sleep/heartbeat timeout, and read-only conflict detection when another fan control app is running.
- Settings window (`SettingsKit`) with 7 languages (`en`, `vi`, `es`, `fr`, `de`, `ja`, `zh-Hans`), °C/°F unit toggle, update interval selection, and GitHub release update checker.
