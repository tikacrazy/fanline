# Changelog

All notable changes to Fanline will be documented in this file.

## [1.0.1] - 2026-12-16

### Fixed
- Multi-fan tracking in `FanlineHelper` (`NSMutableIndexSet`) so returning one fan to Automatic does not clear `Ftst` or stop heartbeat protection for other manual fans.
- Safe `SIGTERM`/`SIGINT` handling in `FanlineHelper` using GCD `dispatch_source` instead of calling Objective-C inside a POSIX signal handler.
- Compiled `SMC.m` with `FANLINE_ENABLE_SMC_WRITE=1` in `FanlineHelper` so privileged fan control works on Apple Silicon (verified on Mac mini M4).

### Changed
- Reduced idle background CPU usage by polling only the menu bar sensor, CPU thermal-protection sensors, active sensor-curve targets, and fan RPM when the popover is closed, caching HID service handles, and adding `0.5s` `NSTimer` tolerance.

## [1.0.0] - 2026-12-16

### Added
- Menu bar temperature & fan RPM monitor with three display styles (temperature only, temperature + RPM, two small lines) and customizable warning colors (orange/red thresholds).
- Popover showing live fan RPM, min/max range, and grouped temperature sensors (CPU average & max, GPU, Memory, SSD, Battery, Power, Airflow) with expandable sensor details.
- Optional privileged fan helper (`FanlineHelper`) over XPC supporting Automatic, Fixed RPM, and Sensor-based linear curve modes.
- Safety protections: hardware min/max RPM clamping inside the helper, 100°C CPU thermal protection reset, automatic reset to macOS Automatic mode on quit/crash/sleep/heartbeat timeout, and read-only conflict detection when another fan control app is running.
- Settings window (`SettingsKit`) with 7 languages (`en`, `vi`, `es`, `fr`, `de`, `ja`, `zh-Hans`), °C/°F unit toggle, update interval selection, and GitHub release update checker.
