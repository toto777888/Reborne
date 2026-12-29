# Reborne

**Ultra-lightweight Android power telemetry & hardware routing monitor with a pure AArch64 Assembly native UI engine (~137 KB APK).**

Reborne measures real-time charger input, battery output, system rail draw (`V_SYS`), conversion efficiency, per-IC temperatures, negotiated fast-charging protocols, and historical power consumption — with zero third-party libraries, zero Gradle bloat, zero Java Views, zero Skia, and zero EGL/OpenGL.

> **Bilingual / Bilingue :** Reborne natively supports **English** and **French** (automatic system locale detection + instant `Auto / Français / English` switch in Settings).

---

## Key Features

### 1. Live Power Flow & PCB Routing Schematic
- **Hardware-adaptive & Full-PCB modes**: Automatically adapts to detected hardware chips, with an optional *Full Hardware Schematic* toggle showing standby ICs (Qi coil, 2:1 charge pump, AFC fast-charge controller).
- **End-to-end power path**:
  `USB-C / Qi Wireless Coil` → `NVDC Buck` & `2:1 Direct Charge Pump (PPS)` → `BATT-FET` → `Main PMIC (V_SYS)` + `Fuel Gauge / Battery` → `CPU Buck (DVFS)` & `Display / LED Boost` → `SoC CPU / GPU`.
- **Per-converter loss split**: During Direct PPS fast charging, separates **NVDC Buck** losses (on `V_SYS` only) from **2:1 Charge Pump** losses (on `P_bat`).
- **Honest estimation markers (`~`)**: Every estimated value (e.g., when a PMIC does not expose `I_VBUS` or `V_SYS`) is explicitly prefixed with `~`, while direct hardware sensor readings are shown without `~`.

### 2. Charger, Battery & Thermal Diagnostics
- **Input & Output telemetry**: Live VBUS voltage, input current/power, cable+charger resistance (`ΔV/ΔI`), battery voltage & OCV, instant/average current, charge rate (`%/h`) & ETA, cell internal resistance (`mΩ`), capacity & health.
- **Tangible throttling detection**: Distinguishes real charger/cable/thermal throttling (VBUS collapse, hardware AICL clamping, official `ThermalHAL` cooling states) from normal end-of-charge CV battery taper.
- **Hardware chip & bus discovery**: Detects USB-C TCPC, charger PMICs, 2:1 charge pumps, wireless Qi receivers, fuel gauges, CPU DVFS bucks, and display boost/backlight controllers along with their communication bus (`I2C`, `SPI`, `SPMI`, `GPIO`, `MIPI-DSI`, `AXI/APB`) and live temperatures.
- **SoC telemetry**: Real Linux `/proc/stat` CPU utilization delta, multi-cluster average CPU frequency, cross-platform GPU clock & duty-cycle load (Qualcomm KGSL, ARM Mali, Samsung Exynos, MediaTek GED, generic `devfreq` with `trans_stat` integration), and real hardware display backlight brightness.

### 3. Consumption Breakdown & Binary Ring-Buffer History
- **Real-time 8-component power model**: Self-calibrating breakdown (Screen, CPU, 4G/5G Modem, Wi-Fi, Bluetooth, NFC, GPS/Sensors, GPU/SoC) computed in AArch64 fixed/floating-point assembly.
- **Ultra-compact binary history (`24 B/min`, max `240 KB` = 7 days)**: Zero-copy `mmap` ring buffer queried and bucket-averaged directly in AArch64 ASM across **1H / 6H / 24H / 7D** windows (Power, Stacked Components, Battery %/°C).
- **Continuous background logging**: Lightweight OS-batched `JobScheduler` service (`HistoryJobService`, 15-min interval, zero WakeLock, persisted across reboots) + passive battery-change logging when the persistent notification is enabled.
- **Cumulative app & subsystem drain**: Uses official `dumpsys batterystats --charged` when elevated (Root / ADB / Shizuku), falling back seamlessly to `UsageStatsManager`.

### 4. Low-Overhead Companion Tools
- **Floating HUD overlay** with configurable opacity (`20%–100%`).
- **Persistent live notification** with throttling alerts.
- **Home screen widgets** (`2×1` Mini and `4×1` Dashboard).
- **Pure AMOLED (`#000000`) theme** and configurable refresh rate (`0.5s / 1.0s / 2.0s`).

---

## Privilege Tiers (Automatic Priority)

Reborne works on any Android 8.0+ device out of the box and automatically upgrades telemetry depth when elevated access is available:

1. **Root (`UID 0`)** — Automatic detection for Magisk, KernelSU, APatch, and SuperSU via a single persistent shell pipe (zero fork per tick).
2. **ADB Hardware Daemon (`UID 2000`)** — Persistent Binder daemon without requiring Shizuku or Root:
   ```bash
   adb shell 'APK=$(pm path com.reborn.power | head -n1 | cut -d: -f2); nohup app_process -Djava.class.path="$APK" / com.reborn.power.AdbServer >/dev/null 2>&1 </dev/null &'
   ```
   *(You can also copy this command directly from Reborne's Settings modal.)*
3. **Shizuku** — Supported via Binder IPC when Shizuku is installed and authorized.
4. **Direct Sysfs / Android API** — Zero-privilege fallback reading world-readable sysfs nodes, `BatteryManager`, and `UsageStatsManager`.

---

## Architecture & Repository Layout

Reborne renders its entire 1080p HD interface directly into an `ANativeWindow` (`RGBA_8888`) using handwritten AArch64 NEON/SDF assembly (`libreborn.so`, ~52 KB, 16 KB page-aligned for zero-extraction `mmap` on Android 15+).

```text
.
├── AndroidManifest.xml             # App manifest (minSdk 26, targetSdk 35, zero-extract .so)
├── build.sh                        # Standalone build script (clang/lld + aapt2 + javac + R8 + apksigner)
├── proguard-rules.pro              # R8 shrinking & obfuscation rules
├── native/
│   ├── reborn_arm64.s              # Pure AArch64 core: sysfs I/O, physics engine, mmap history, power model
│   ├── reborn_font_arm64.s         # 8-bit anti-aliased Roboto atlas blitter & SDF/NEON graphics primitives
│   ├── reborn_ui_arm64.s           # Native UI engine: lifecycle, touch/fling, header, Tab 0 & FR/EN helpers
│   └── reborn_ui_tab1_arm64.s      # Tab 1 (real-time donut, history charts, cumulative drain) & Settings modal
├── src/
│   ├── com/reborn/power/
│   │   ├── MainActivity.java       # Slim SurfaceView host & JNI bridge
│   │   ├── NativeCore.java         # JNI declarations for libreborn.so
│   │   ├── FontAtlas.java          # Runtime Roboto alpha-atlas rasterizer (0 bytes stored in APK)
│   │   ├── PowerCollector.java     # Multi-tier telemetry collector, chip/protocol/throttle/GPU engine
│   │   ├── SubsystemEstimator.java # Hardware backlight, /proc/stat CPU load, cluster freq & ASM model bridge
│   │   ├── HistoryStore.java       # 24-byte/min binary ring-buffer writer & native UI feeder
│   │   ├── HistoryJobService.java  # 15-min OS-batched background history logger
│   │   ├── ConsumptionAnalyzer.java# BatteryStats & UsageStats per-app/subsystem analyzer
│   │   ├── TelemetrySnapshot.java  # Snapshot data model
│   │   ├── AdbServer.java          # Standalone UID 2000 Binder telemetry daemon
│   │   ├── AdbBridge.java          # Client Binder bridge to AdbServer
│   │   ├── ShizukuBridge.java      # Direct Shizuku Binder IPC client
│   │   ├── RebornShizukuProvider.java # ContentProvider handshake for Shizuku/ADB Binder delivery
│   │   ├── MonitorService.java     # Optional persistent notification service
│   │   ├── OverlayService.java     # Optional floating HUD overlay
│   │   ├── WidgetUpdater.java      # 2×1 & 4×1 AppWidget renderer
│   │   ├── WidgetMiniProvider.java # 2×1 widget receiver
│   │   ├── WidgetFullProvider.java # 4×1 widget receiver
│   │   ├── RebornPrefs.java        # SharedPreferences & snapshot cache
│   │   ├── I18n.java               # Zero-allocation FR/EN locale helper
│   │   └── Fmt.java                # Fixed-point formatting utilities
│   └── moe/shizuku/api/
│       └── BinderContainer.java    # Shizuku Binder Parcelable container
└── res/                            # Adaptive launcher icon, widget layouts & styles
```

---

## Building from Source

### Prerequisites
- Linux / macOS shell with `bash`, `python3`, and `7z` (`p7zip-full`)
- **JDK 11+** (`javac`, `keytool`)
- **Android SDK** (`build-tools`, `platforms/android-35` or newer) and **Android NDK** (`clang`, `ld.lld`, `llvm-objcopy`)

### Build Commands
```bash
export ANDROID_HOME=/path/to/Android/Sdk
chmod +x build.sh
./build.sh
```

`build.sh` automatically detects the newest installed `build-tools`, `platforms`, and `ndk` under `$ANDROID_HOME`, assembles `libreborn.so` with 16 KB page alignment, shrinks Java bytecode with R8, and produces `reborne.apk`.

### Custom Signing (Release Builds)
By default, `./build.sh` generates a local development keystore (`reborn-debug.keystore`, ignored by Git). For release builds, pass your own keystore via environment variables:
```bash
KEYSTORE=/path/to/release.keystore \
KEY_ALIAS=myalias \
KEYSTORE_PASS=... \
KEY_PASS=... \
./build.sh
```

### Install via ADB
```bash
adb install -r reborne.apk
```

---

## Compatibility
- **OS**: Android 8.0 (API 26) through Android 17 (API 37)
- **ABI**: `arm64-v8a` (64-bit ARM, 16 KB ELF page-aligned)
- **Tested SoC / PMIC families**: Google Tensor (`S2MPG10/11`, `MAX77759`, `PCA9468`, `IDT P9221/P9412`, Mali), Qualcomm Snapdragon (`PM8xxx`, `SMB139x`, Adreno KGSL), Samsung Exynos / AFC, MediaTek (`MT63xx`, GED), Unisoc (`SC27xx`, `SGM4154x`, `OCP8137`, Mali `devfreq`).
