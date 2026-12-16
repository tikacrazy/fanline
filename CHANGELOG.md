# Changelog

All notable changes to Fanline will be documented in this file.

## [1.0.0] - 2026-12-16

### Added
- Menu bar temperature & fan RPM monitor with three display styles (temperature only, temperature + RPM, two small lines) and customizable warning colors (orange/red thresholds).
- Popover showing live fan RPM, min/max range, and grouped temperature sensors (CPU average & max, GPU, Memory, SSD, Battery, Power, Airflow) with expandable sensor details.
- Optional privileged fan helper (`FanlineHelper`) over XPC supporting Automatic, Fixed RPM, and Sensor-based linear curve modes.
- Safety protections: hardware min/max RPM clamping inside the helper, 100°C CPU thermal protection reset, automatic reset to macOS Automatic mode on quit/crash/sleep/heartbeat timeout, and read-only conflict detection when another fan control app is running.
- Settings window (`SettingsKit`) with 7 languages (`en`, `vi`, `es`, `fr`, `de`, `ja`, `zh-Hans`), °C/°F unit toggle, update interval selection, and GitHub release update checker.
