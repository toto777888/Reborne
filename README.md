<p align="center">
  <img src="docs/banner.svg" alt="Reborne — Pure ARM64 ASM Android Power Telemetry" width="100%" />
</p>

<p align="center">
  <img src="https://img.shields.io/badge/APK_Size-~141_KB-22D3EE?style=flat-square&logo=android&logoColor=white" alt="APK Size ~141 KB" />
  <img src="https://img.shields.io/badge/Native_UI-AArch64_ASM-10B981?style=flat-square" alt="AArch64 ASM" />
  <img src="https://img.shields.io/badge/Android-8.0%2B_(API_26%E2%80%9335)-A855F7?style=flat-square" alt="Android 8.0+" />
  <img src="https://img.shields.io/badge/Page_Alignment-16_KB_Ready-F59E0B?style=flat-square" alt="16 KB Page Aligned" />
  <img src="https://img.shields.io/badge/License-GPL--3.0--or--later-10B981?style=flat-square" alt="GPL-3.0-or-later" />
  <img src="https://img.shields.io/badge/Languages-English_%7C_Fran%C3%A7ais-3B82F6?style=flat-square" alt="English and French" />
</p>

---

### ⚡ Why Reborne?

Most battery monitors either show a rough guess of charging watts or ship megabytes of frameworks just to draw a few numbers.

**Reborne** takes the opposite route: it reads your phone's real power hardware (`VBUS`, `PMIC`, `2:1 charge pump`, `Qi wireless coil`, `fuel gauge`, `ThermalHAL`, `CPU/GPU` rails) and draws an entire **1080p HD interactive interface directly in handwritten AArch64 Assembly** — no Gradle bloat, no third-party SDKs, no Java Views, no Skia, and no OpenGL/EGL overhead.

The whole signed app fits in **~141 KB** (`~53 KB` of native ARM64 machine code) and runs effortlessly on phones, tablets, and foldables in **English** and **French**.

---

### 🔌 Live Power Flow & PCB Routing

Watch energy travel across your device's actual power path in real time — from the **USB-C port** or **Qi wireless coil**, through the **NVDC Buck** and **2:1 Direct Charge Pump (PPS)**, past the **BATT-FET**, into your **Battery** and **Main PMIC (`V_SYS`)**, and all the way down to the **CPU DVFS Buck**, **Display Boost**, and **SoC CPU/GPU**.

<p align="center">
  <img src="docs/flow-schematic.svg" alt="Reborne Power Flow & PCB Routing Schematic" width="100%" />
</p>

- **Hardware-adaptive & Full-PCB modes** — shows only your device's active power path by default, or toggle *Full Hardware Schematic* in Settings to reveal standby chips too.
- **Per-converter loss split** — during Direct PPS fast charging, separates NVDC Buck losses (powering `V_SYS`) from 2:1 Charge Pump losses (powering the battery).
- **Honest `~` estimation markers** — direct hardware sensor readings appear cleanly as-is, while any reconstructed value (when a PMIC hides `I_VBUS` or `V_SYS`) is transparently prefixed with `~`.
- **Real throttling detection** — tells genuine charger/cable/thermal throttling (VBUS collapse, AICL clamping, `ThermalHAL` cooling states) apart from normal end-of-charge CV tapering.

---

### 📊 Real-Time Breakdown, 7-Day History & 2-Column Wide Mode

Rotate your phone, open Reborne on a tablet, or unfold your device: the native ASM renderer automatically switches to a **full-width 2-column dashboard** with a compact single-row header and zero stretching.

<p align="center">
  <img src="docs/dashboard-preview.svg" alt="Reborne 2-Column Adaptive Dashboard Preview" width="100%" />
</p>

- **8-component live power model** — Screen (real hardware backlight), CPU (`/proc/stat` delta + multi-cluster freq), 4G/5G Modem, Wi-Fi, Bluetooth, NFC, GPS/Sensors, and GPU/SoC (Qualcomm KGSL, ARM Mali, Exynos, MediaTek GED, generic `devfreq`).
- **Featherweight binary history (`24 B/min`, max `240 KB` = 7 days)** — zero-copy `mmap` ring buffer queried directly in ARM64 ASM across **1H / 6H / 24H / 7D** windows (*Power*, *Components*, *Battery %/°C*), kept up to date in the background via OS-batched `JobScheduler` (zero WakeLock).
- **Cumulative app & subsystem drain** — parses official `dumpsys batterystats --charged` when elevated, or falls back smoothly to `UsageStatsManager`.
- **Handy companions** — Floating HUD overlay (adjustable `20%–100%` opacity), persistent notification with throttling alerts, `2×1` & `4×1` home screen widgets, and a pure `#000000` AMOLED theme.

---

### 🚀 Quick Start & Privilege Modes

Reborne works out of the box on any **Android 8.0+ (ARM64)** device, and automatically unlocks deeper hardware sensors when elevated access is present:

| Tier | How it works | What it unlocks |
| :--- | :--- | :--- |
| **1. Root (`UID 0`)** | Automatic (Magisk, KernelSU, APatch, SuperSU) via a single persistent shell pipe | Full sysfs access, all PMIC/ADC nodes, `ThermalHAL`, `batterystats` |
| **2. ADB Mode (`UID 2000`)** | Standalone zero-Shizuku Binder daemon (`AdbServer`) | Deep sysfs, Qualcomm/Pixel/Exynos chip discovery, `ThermalHAL`, `batterystats` |
| **3. Shizuku** | Direct Binder IPC | Same privileged telemetry when Shizuku is running |
| **4. Standard API** | Zero setup needed | BatteryManager, world-readable sysfs, `UsageStatsManager` |

#### Launching ADB Mode (no Root, no Shizuku required)

Connect your phone via USB (or Wireless ADB) and run:

```bash
adb shell 'APK=$(pm path com.reborne.power | head -n1 | cut -d: -f2); setsid app_process -Djava.class.path="$APK" / com.reborne.power.AdbServer </dev/null >/dev/null 2>&1 &'
```

> 💡 **Tip:** You can also copy this exact command with one tap from **Reborne → Settings (⚙) → Copy ADB Command**. The daemon reconnects automatically whenever you reopen or update the app (it only needs to be restarted after a phone reboot).

---

### 🛠️ Building from Source

Reborne uses a single self-contained build script — no Gradle daemon, no Maven downloads, compiles in ~10 seconds.

#### Prerequisites
- Linux or macOS with `bash`, `python3`, and `7z` (`p7zip-full`)
- **JDK 11+** (`javac`, `keytool`)
- **Android SDK** (`build-tools`, `platforms/android-35`+) & **Android NDK** (`clang`, `ld.lld`, `llvm-objcopy`)

#### Build & Install

```bash
git clone https://github.com/toto777888/Reborne.git
cd Reborne
export ANDROID_HOME=/path/to/Android/Sdk   # auto-detected if in ~/Android/Sdk
./build.sh
adb install -r reborne.apk
```

<details>
<summary><strong>🔐 Custom release signing</strong></summary>

By default, `./build.sh` generates a local development keystore (`reborne-debug.keystore`, ignored by Git). For release builds, pass your own keystore via environment variables:

```bash
KEYSTORE=/path/to/release.keystore \
KEY_ALIAS=myalias \
KEYSTORE_PASS=... \
KEY_PASS=... \
./build.sh
```

</details>

<details>
<summary><strong>🗂️ Project Architecture & File Map</strong></summary>

Reborne renders its interface straight into an `ANativeWindow` (`RGBA_8888`) using handwritten AArch64 NEON & SDF assembly (`libreborne.so`, ~53 KB, `extractNativeLibs="false"`, strictly **16 KB page-aligned** for Android 15+ zero-extraction `mmap`).

```text
.
├── AndroidManifest.xml                # App manifest (minSdk 26, targetSdk 35, zero-extract .so)
├── LICENSE                            # GNU GPL-3.0-or-later license
├── build.sh                           # Standalone reproducible build script (--unsigned for F-Droid)
├── proguard-rules.pro                 # R8 shrinking & obfuscation rules
├── docs/                              # Vector SVG visuals for README
├── fastlane/metadata/android/         # F-Droid & Fastlane store listings (en-US, fr-FR, icon & screenshots)
├── fdroid/com.reborne.power.yml       # Ready-to-submit official F-Droid (fdroiddata) build recipe
├── .github/workflows/release.yml      # Automated GitHub Releases APK builder on v* tags
├── native/
│   ├── reborne_arm64.s                # Pure AArch64 core: sysfs I/O, physics engine, mmap history, power model
│   ├── reborne_font_arm64.s           # 8-bit AA Roboto blitter & SDF/NEON graphics primitives
│   ├── reborne_ui_arm64.s             # Native UI engine: adaptive 1/2-col viewport, touch/fling, header, Tab 0
│   └── reborne_ui_tab1_arm64.s        # Tab 1 (live donut, history charts, cumulative drain) & 2-col Settings modal
├── src/
│   ├── com/reborne/power/
│   │   ├── MainActivity.java          # Slim SurfaceView host & JNI bridge
│   │   ├── NativeCore.java            # JNI bindings for libreborne.so
│   │   ├── FontAtlas.java             # One-shot runtime Roboto alpha-atlas rasterizer (0 B stored in APK)
│   │   ├── PowerCollector.java        # Multi-tier collector + universal chip/protocol/throttle/GPU discovery
│   │   ├── SubsystemEstimator.java    # Hardware backlight, /proc/stat CPU load, cluster freq & ASM model bridge
│   │   ├── HistoryStore.java          # 24 B/min binary ring-buffer writer & native UI feeder
│   │   ├── HistoryJobService.java     # 15-min OS-batched background history logger
│   │   ├── ConsumptionAnalyzer.java   # BatteryStats & UsageStats per-app/subsystem analyzer
│   │   ├── TelemetrySnapshot.java     # Telemetry data model
│   │   ├── AdbServer.java             # Standalone UID 2000 Binder telemetry daemon
│   │   ├── AdbBridge.java             # Client Binder bridge to AdbServer
│   │   ├── ShizukuBridge.java         # Direct Shizuku Binder IPC client
│   │   ├── ReborneShizukuProvider.java# ContentProvider handshake for Shizuku/ADB Binder delivery
│   │   ├── MonitorService.java        # Persistent notification & throttling alert service
│   │   ├── OverlayService.java        # Floating HUD overlay service
│   │   ├── WidgetUpdater.java         # 2×1 & 4×1 AppWidget renderer
│   │   ├── WidgetMiniProvider.java    # 2×1 widget receiver
│   │   ├── WidgetFullProvider.java    # 4×1 widget receiver
│   │   ├── RebornePrefs.java          # SharedPreferences & snapshot cache
│   │   ├── I18n.java                  # Zero-allocation EN/FR locale helper
│   │   └── Fmt.java                   # Fixed-point formatting utilities
│   └── moe/shizuku/api/
│       └── BinderContainer.java       # Shizuku Binder Parcelable container
└── res/                               # Adaptive vector launcher icon, widget layouts & theme
```

</details>

---

### 📦 F-Droid & Releases

Reborne is 100% free and open-source software (**GPL-3.0-or-later**) with zero proprietary libraries, zero trackers, zero ads, and zero `INTERNET` permission:
- **Reproducible source build** (`UNSIGNED=1 ./build.sh` — works without `7z` or Gradle)
- **Fastlane metadata** included under `fastlane/metadata/android/` (`en-US` & `fr-FR`)
- **Official F-Droid recipe** ready in [`fdroid/com.reborne.power.yml`](fdroid/com.reborne.power.yml)
- **GitHub Releases** automated via [`.github/workflows/release.yml`](.github/workflows/release.yml) on every `v*` tag (compatible with **IzzyOnDroid**)

---

### 🤝 Contributing & License

Found a new PMIC, charge pump, Qi controller, or GPU sysfs layout on your device? Issues and pull requests are welcome at [github.com/toto777888/Reborne](https://github.com/toto777888/Reborne)!

Licensed under the **GNU General Public License v3.0 or later** — see [`LICENSE`](LICENSE) for details.
