package com.reborne.power;

import java.util.ArrayList;
import java.util.List;

/**
 * Snapshot of all power, resistance, efficiency, protocol, and hardware chip metrics.
 */
public final class TelemetrySnapshot {
    public static final int MODE_ANDROID_API = 0;
    public static final int MODE_SYSFS_DIRECT = 1;
    public static final int MODE_SHIZUKU = 2;
    public static final int MODE_ROOT = 3;
    public static final int MODE_ADB = 4;

    public long timestampMs;
    public int privilegeMode = MODE_ANDROID_API;
    public boolean plugged;
    public int pluggedType; // BatteryManager.BATTERY_PLUGGED_*

    // Input (Borne / Chargeur)
    public long vInUv;
    public long iInUa;
    public long vInMaxUv;
    public long iInMaxUa;
    public long iInputLimitUa; // AICL active limit
    public long pInMw;
    public long rInMohm = -1;
    public int rInMethod; // 0=N/A, 1=dV/dI, 2=V_drop
    public boolean hasLiveVbus;
    public boolean hasLiveInputCurrent;
    public boolean pInEstimated;
    public boolean aiclActive;

    // Buck / Charger Output Stage
    public long vChgUv;
    public long iChgUa;
    public long pChgMw;
    public boolean hasBuckOutput;

    // Output (Batterie)
    public long vBatUv;
    public long vOcvUv;
    public long iBatUa; // signed: + charging, - discharging
    public long iBatAvgUa;
    public long pBatMw; // signed
    public long pBatOutMw; // >= 0: power leaving battery
    public long rBatMohm = -1;
    public int rBatMethod; // 0=N/A, 1=Fuel Gauge, 2=OCV, 3=dV/dI
    public int socPercent;
    public int tempDeciC;
    public long chargeCounterUah;
    public long chargeFullUah;
    public long chargeDesignUah;
    public int cycleCount = -1;
    public String statusStr = "Inconnu";
    public String healthStr = "Bon";
    public String techStr = "Li-ion";
    public float chargeRatePctPerHr;
    public int etaMinutes = -1;

    // System Power & Conversion Efficiency
    public long vSysUv; // NVDC V_SYS system rail voltage (uV)
    public boolean vSysMeasured;
    public long pSysMw; // power used by phone for operation
    public boolean pSysEstimated;
    public long pLossMw = -1;
    public long effPmicPermille = -1; // 0..1000
    public long effGlobalPermille = -1; // 0..1000
    // Per-converter split when Direct Charge Pump (2:1 PPS) runs alongside NVDC Buck
    public long pLossBuckMw = -1;
    public long effBuckPermille = -1;
    public long pLossPumpMw = -1;
    public long effPumpPermille = -1;

    public boolean isEffPmicEstimated() {
        return effPmicPermille >= 0 && (!hasBuckOutput || pInEstimated);
    }

    // Reverse Wireless Charging (Qi TX / Battery Share / PowerShare)
    public boolean rtxActive;
    public boolean rtxTransferring;
    public boolean rtxMeasured;
    public long pRtxMw;
    public long vRtxUv;
    public long iRtxUa;

    // Protocols Negotiated
    public String activeProtocol = "Sur batterie";
    public String chargeType = "";
    public String pdRevision = "";
    public final List<String> protocolBadges = new ArrayList<>();
    public final List<String> pdProfiles = new ArrayList<>();

    // Charger Throttling Detection (excludes end-of-charge CV battery taper)
    public boolean isThrottled;
    public int throttlePercent; // 0..99 (% reduction from negotiated capability)
    public String throttleReason = "";
    public boolean isEndOfChargeTaper;

    // Live Subsystem Power Breakdown (Écran, CPU, Modem, Wi-Fi, BT, NFC, GPS, Autres)
    public SubsystemEstimator.Breakdown subsystems;
    public int cpuCurMhz;
    public int gpuCurMhz;
    public int gpuLoadPct = -1;
    public boolean gpuLoadEstimated;
    public boolean cpuLoadMeasured;
    public int cpuBuckEffPct = 90;
    public boolean brightnessMeasured;

    // Hardware Chips & Live Per-Chip Thermal Sensors (°C, NaN if unavailable)
    public float tempCpuC = Float.NaN;
    public float tempGpuC = Float.NaN;
    public float tempTpuC = Float.NaN;
    public float tempPmicC = Float.NaN;
    public float tempPumpC = Float.NaN;
    public float tempQiC = Float.NaN;
    public float tempSkinC = Float.NaN;
    public float tempDispC = Float.NaN;
    public final List<ChipInfo> chips = new ArrayList<>();

    public static final class ChipInfo {
        public final String role;
        public final String model;
        public final String details;

        public ChipInfo(String role, String model, String details) {
            this.role = role;
            this.model = model;
            this.details = details;
        }
    }

    public String getModeLabel() {
        switch (privilegeMode) {
            case MODE_ROOT: return "ROOT";
            case MODE_ADB: return "ADB";
            case MODE_SHIZUKU: return "SHIZUKU";
            case MODE_SYSFS_DIRECT: return "SYSFS";
            default: return "STD API";
        }
    }

    public String getRInMethodLabel() {
        switch (rInMethod) {
            case 1: return "ΔV/ΔI";
            case 2: return "Chute V";
            default: return "—";
        }
    }

    public String getRBatMethodLabel() {
        switch (rBatMethod) {
            case 1: return "Fuel Gauge";
            case 2: return "OCV";
            case 3: return "ΔV/ΔI";
            default: return "—";
        }
    }
}
