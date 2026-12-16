<p align="center"><img src="docs/icon.png" width="128" alt="Fanline icon" /></p>

<h1 align="center">Fanline</h1>
<p align="center"><b>Temperatures and fan control in your Mac menu bar.</b><br/>A lightweight native menu bar app for monitoring Mac temperatures and controlling fans, free and open source.</p>

<p align="center">
  <a href="../../releases/latest"><b>⬇️ Download</b></a> ·
  <a href="https://tikacrazy.github.io/fanline/">🌐 Website</a> ·
  <a href="../../issues">🐛 Report a bug</a> ·
  <a href="../../issues">💡 Request a feature</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-1.0.3-EA580C?style=flat-square" alt="version 1.0.3" />
  <img src="https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-0EA5E9?style=flat-square" alt="Universal" />
  <img src="https://img.shields.io/badge/license-MIT-22C55E?style=flat-square" alt="MIT license" />
</p>

<p align="center"><img src="docs/screenshot.png" width="330" alt="Fanline popover showing fan speed and grouped temperatures" /></p>

## Why Fanline?

Fanline is a simple, native Objective-C menu bar app for checking your Mac's temperatures (CPU, GPU, SSD, Memory, Power, and more) at a glance — and optionally controlling fan speeds with custom curves.

> Looking for CPU, GPU, RAM, network, disk, battery, and top apps instead? Check out [**Pulseline**](https://github.com/tikacrazy/pulseline).

Reading temperatures and fan speeds requires **no administrator password** and **no background helper**. Only changing fan speeds installs a small privileged helper.

## ✨ Features

- **Menu bar display**: temperature only (`52°`), temperature + RPM (`52° · 1,840`), or two compact lines.
- **Threshold colors**: turns orange above 85°C and red above 95°C (configurable in Settings).
- **Grouped sensors**: CPU (average & max), GPU, Memory, SSD (`NAND CH0 temp`), Battery, Power, and Airflow, with expandable per-sensor details.
- **Fan control modes**: Automatic (macOS default), Fixed RPM slider, or Sensor-based linear curve (start/max temperature).
- **Conflict detection**: automatically switches to read-only mode if another fan control app (such as Macs Fan Control, TG Pro, smcFanControl, or Stats fan control) is running.
- **7 languages**: English, Vietnamese, Spanish, French, German, Japanese, and Simplified Chinese.

## 🛡️ Is it safe?

Fanline is built with multiple hardware safety layers:

1. **Strict helper scope**: The privileged helper (`io.github.tikacrazy.fanline.helper`) only accepts fan control commands (`setFan`, `resetAllFans`, `heartbeat`). It does not expose arbitrary SMC key writes.
2. **Hardware bounds clamping**: The helper reads `F<n>Mn` (min RPM) and `F<n>Mx` (max RPM) directly from `AppleSMC` and clamps every target RPM within that safe hardware range.
3. **100°C Thermal Protection**: If the highest CPU core exceeds 100°C while under manual/sensor control, Fanline immediately resets all fans to macOS Automatic mode and notifies you.
4. **Automatic fail-safe**: Fans are automatically returned to Automatic mode when Fanline quits, crashes, loses heartbeat for 10 seconds, or when your Mac sleeps or shuts down.

> **Security note on ad-hoc signing:** Fanline is free and ad-hoc signed (not notarized with a paid Apple Developer ID). The helper configures `setCodeSigningRequirement:` with `identifier "io.github.tikacrazy.fanline"`, though ad-hoc signatures cannot fully prevent local spoofing — which is why the helper restricts its XPC API strictly to safe clamped fan speeds.

## 🔄 Switching from Macs Fan Control

If you currently use **Macs Fan Control**:

1. Open Macs Fan Control, set all fans back to **Automatic**, and quit Macs Fan Control **before** installing Fanline's fan helper.
2. Move Macs Fan Control to the Trash.
3. Remove its privileged helper using its built-in menu option, or remove its helper files manually with administrator privileges:
   ```bash
   sudo launchctl bootout system/com.crystalidea.macsfancontrol.smcwrite 2>/dev/null || true
   sudo rm -f /Library/PrivilegedHelperTools/com.crystalidea.macsfancontrol.smcwrite \
              /Library/LaunchDaemons/com.crystalidea.macsfancontrol.smcwrite.plist
   ```

### Uninstalling Fanline's helper manually

If you removed `Fanline.app` before clicking **Uninstall Fan Helper…** in Settings, remove the helper manually:

```bash
sudo launchctl bootout system/io.github.tikacrazy.fanline.helper 2>/dev/null || true
sudo rm -f /Library/PrivilegedHelperTools/io.github.tikacrazy.fanline.helper \
           /Library/LaunchDaemons/io.github.tikacrazy.fanline.helper.plist
```

## 🖥️ Tested Hardware

- **Tested on:** Mac mini M4 (`Mac16,10`), macOS 26.2 (1 fan, 1000–4900 RPM). Verified temperature reading (CPU average & SSD), Fixed RPM (`2500` RPM), Sensor-based curve (`30–60°C`), Automatic reset, sleep/wake restoration, out-of-range RPM clamping, and fail-safe reset on app kill (`kill -9`).
- **Untested on:** Intel Macs (SMC `fpe2`/`sp78` decoding is implemented but not verified on Intel hardware), and multi-fan Macs (multi-fan `Ftst` tracking is unit-tested).

## 🚀 Installation

### Download

1. Download `Fanline-1.0.0.zip` from the [latest release](../../releases/latest) and unzip it.
2. Move **Fanline.app** to `/Applications`.
3. On first launch, if macOS blocks the unsigned/ad-hoc app, open **System Settings → Privacy & Security → Open Anyway**, or run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Fanline.app
   ```

### Build from source

```bash
make build
make test
make probe   # Print all detected fans and sensors
make install
```

## 🙏 Acknowledgements

Fanline's `AppleSMC` IOKit struct layout and `IOHIDEventSystemClient` sensor discovery follow standard open-source macOS conventions documented by projects such as `smcFanControl` and `Stats` (MIT License), implemented cleanly from scratch in Objective-C.

## 📄 License

MIT License — see [LICENSE](LICENSE).
