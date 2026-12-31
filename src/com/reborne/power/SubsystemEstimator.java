package com.reborne.power;

import android.bluetooth.BluetoothAdapter;
import android.content.Context;
import android.content.res.Resources;
import android.content.res.XmlResourceParser;
import android.location.LocationManager;
import android.media.AudioManager;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.wifi.WifiManager;
import android.nfc.NfcAdapter;
import android.os.PowerManager;
import android.provider.Settings;

import org.xmlpull.v1.XmlPullParser;

/**
 * Zero-Shizuku hardware-grounded subsystem power estimator & self-calibrating model.
 * Delegates CPU frequency polling AND 8-component physics/calibration/scaling math to pure ASM.
 */
public final class SubsystemEstimator {

    public static final class Breakdown {
        public long screenMw, cpuMw, modemMw, wifiMw, btMw, nfcMw, gpsSensorsMw, otherMw, totalMw;
        public int cpuLoadPct, screenBrightnessPct, cpuCurMhz;
        public boolean screenOn, wifiActive, cellularActive, btOn, nfcOn, gpsOn, calibrated, brightnessMeasured, cpuLoadMeasured;
    }

    private final Context appCtx;
    private final PowerManager pm;
    private final WifiManager wm;
    private final ConnectivityManager cm;
    private final LocationManager lm;
    private final AudioManager am;
    private final NfcAdapter nfc;

    private final int cpuCount;
    private final long[] cpuMinFreqKhz;
    private final long[] cpuMaxFreqKhz;
    private long prevCpuTotal = 0L;
    private long prevCpuIdle = 0L;
    private int lastRealCpuPct = -1;
    private final int[] asmIn = new int[18];
    private final int[] asmOut = new int[11];

    // Factory power_profile.xml baseline values (mA @ ~3.85V)
    private int ppScreenOnMa = 90, ppScreenFullMa = 320, ppCpuActiveMa = 280;
    private int ppWifiOnMa = 18, ppWifiActiveMa = 110;
    private int ppModemIdleMa = 25, ppModemActiveMa = 220;
    private int ppBtOnMa = 12, ppGpsOnMa = 65, ppAudioMa = 35;
    private double ppBatteryCapacityMah = 0.0;

    // Self-calibrated parameters (persisted in RebornePrefs)
    private int calBaseMw;
    private int calScreenMw;
    private int calCount;
    private long lastCalSaveMs = 0L;

    public SubsystemEstimator(Context ctx) {
        this.appCtx = ctx.getApplicationContext();
        this.pm = (PowerManager) appCtx.getSystemService(Context.POWER_SERVICE);
        this.wm = (WifiManager) appCtx.getSystemService(Context.WIFI_SERVICE);
        this.cm = (ConnectivityManager) appCtx.getSystemService(Context.CONNECTIVITY_SERVICE);
        this.lm = (LocationManager) appCtx.getSystemService(Context.LOCATION_SERVICE);
        this.am = (AudioManager) appCtx.getSystemService(Context.AUDIO_SERVICE);
        NfcAdapter n = null;
        try { n = NfcAdapter.getDefaultAdapter(appCtx); } catch (Throwable ignored) {}
        this.nfc = n;

        int cores = Math.max(1, Math.min(16, Runtime.getRuntime().availableProcessors()));
        this.cpuCount = cores;
        this.cpuMinFreqKhz = new long[cores];
        this.cpuMaxFreqKhz = new long[cores];
        for (int i = 0; i < cores; i++) {
            long minF = NativeCore.readSysfsLong("/sys/devices/system/cpu/cpu" + i + "/cpufreq/cpuinfo_min_freq");
            if (minF <= 0L || minF >= 10_000_000L) {
                minF = NativeCore.readSysfsLong("/sys/devices/system/cpu/cpu" + i + "/cpufreq/scaling_min_freq");
            }
            cpuMinFreqKhz[i] = (minF > 50_000L && minF < 10_000_000L) ? minF : 300_000L;
            long maxF = NativeCore.readSysfsLong("/sys/devices/system/cpu/cpu" + i + "/cpufreq/cpuinfo_max_freq");
            cpuMaxFreqKhz[i] = (maxF > 100_000L && maxF < 10_000_000L) ? maxF : 2_400_000L;
        }

        loadPowerProfile();
        calBaseMw = Math.round(RebornePrefs.getCalibBaseMw(appCtx));
        calScreenMw = Math.round(RebornePrefs.getCalibScreenMw(appCtx));
        calCount = RebornePrefs.getCalibCount(appCtx);
    }

    private void loadPowerProfile() {
        try {
            Resources sysRes = Resources.getSystem();
            int id = sysRes.getIdentifier("power_profile", "xml", "android");
            if (id == 0) return;
            XmlResourceParser p = sysRes.getXml(id);
            String itemName = null;
            int event;
            while ((event = p.next()) != XmlPullParser.END_DOCUMENT) {
                if (event == XmlPullParser.START_TAG && "item".equals(p.getName())) {
                    itemName = p.getAttributeValue(null, "name");
                } else if (event == XmlPullParser.TEXT && itemName != null) {
                    double v = parseDouble(p.getText(), -1);
                    if (v > 0) applyProfileItem(itemName, v);
                    itemName = null;
                } else if (event == XmlPullParser.END_TAG) {
                    itemName = null;
                }
            }
            p.close();
        } catch (Throwable ignored) {}
    }

    private void applyProfileItem(String name, double v) {
        int iv = (int) Math.round(v);
        switch (name) {
            case "screen.on":
            case "screen.on.display0": ppScreenOnMa = iv; break;
            case "screen.full":
            case "screen.full.display0": ppScreenFullMa = iv; break;
            case "cpu.active": ppCpuActiveMa = Math.max(80, iv * 3); break;
            case "wifi.on": ppWifiOnMa = iv; break;
            case "wifi.active": ppWifiActiveMa = iv; break;
            case "radio.active":
            case "modem.controller.rx": ppModemActiveMa = iv; break;
            case "radio.on":
            case "modem.controller.idle": ppModemIdleMa = iv; break;
            case "bluetooth.controller.idle":
            case "bluetooth.on": ppBtOnMa = Math.max(4, iv); break;
            case "gps.on": ppGpsOnMa = iv; break;
            case "audio": ppAudioMa = iv; break;
            case "battery.capacity": ppBatteryCapacityMah = v; break;
        }
    }

    public long getDesignCapacityUah() {
        return ppBatteryCapacityMah >= 500.0 ? Math.round(ppBatteryCapacityMah * 1000.0) : 0L;
    }

    public void primeCpuStat(String cpuStatLine) {
        parseCpuStatDelta(cpuStatLine);
    }

    public Breakdown estimate(long vBatUv, long measuredTotalMw, boolean isUnpluggedDischarging) {
        return estimate(vBatUv, measuredTotalMw, isUnpluggedDischarging, -1, null);
    }

    public Breakdown estimate(long vBatUv, long measuredTotalMw, boolean isUnpluggedDischarging,
                              int hwBrightnessPct, String cpuStatLine) {
        Breakdown b = new Breakdown();
        int vBatMv = vBatUv > 2_500_000L ? (int) (vBatUv / 1000L) : 3900;

        b.screenOn = (pm == null) || pm.isInteractive();
        int rawBr = 120;
        if (hwBrightnessPct >= 0 && hwBrightnessPct <= 100) {
            b.screenBrightnessPct = hwBrightnessPct;
            b.brightnessMeasured = true;
            rawBr = (hwBrightnessPct * 255 + 50) / 100;
        } else {
            int sysBr = readDirectBacklightPct();
            if (sysBr >= 0) {
                b.screenBrightnessPct = sysBr;
                b.brightnessMeasured = true;
                rawBr = (sysBr * 255 + 50) / 100;
            } else {
                try { rawBr = Settings.System.getInt(appCtx.getContentResolver(), Settings.System.SCREEN_BRIGHTNESS, 120); }
                catch (Throwable ignored) {}
                rawBr = Math.max(0, Math.min(255, rawBr));
                b.screenBrightnessPct = (rawBr * 100 + 127) / 255;
                b.brightnessMeasured = false;
            }
        }
        if (!b.screenOn) {
            b.screenBrightnessPct = 0;
            rawBr = 0;
        }

        String statLine = (cpuStatLine != null && !cpuStatLine.isEmpty()) ? cpuStatLine : readDirectProcStat();
        int realCpu = parseCpuStatDelta(statLine);
        if (realCpu >= 0) {
            b.cpuLoadPct = realCpu;
            b.cpuLoadMeasured = true;
        } else {
            int freqLoad = readNormalizedFreqLoadPct();
            if (freqLoad >= 0) {
                b.cpuLoadPct = freqLoad;
            } else {
                int asmLoad = NativeCore.readCpuLoadPct(cpuCount, cpuMaxFreqKhz);
                b.cpuLoadPct = asmLoad >= 0 ? asmLoad : 20;
            }
            b.cpuLoadMeasured = false;
        }
        b.cpuCurMhz = readCpuAvgMhz();

        boolean wifiOn = false, cellNet = false, wifiNet = false, audioActive = false;
        try { wifiOn = wm != null && wm.isWifiEnabled(); } catch (Throwable ignored) {}
        try {
            if (cm != null) {
                Network net = cm.getActiveNetwork();
                NetworkCapabilities nc = net != null ? cm.getNetworkCapabilities(net) : null;
                if (nc != null) {
                    wifiNet = nc.hasTransport(NetworkCapabilities.TRANSPORT_WIFI);
                    cellNet = nc.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR);
                }
            }
        } catch (Throwable ignored) {}
        b.wifiActive = wifiOn || wifiNet;
        b.cellularActive = cellNet;
        try {
            BluetoothAdapter ba = BluetoothAdapter.getDefaultAdapter();
            b.btOn = (ba != null && ba.isEnabled());
        } catch (Throwable ignored) {}
        try { b.nfcOn = (nfc != null && nfc.isEnabled()); } catch (Throwable ignored) {}
        try { b.gpsOn = lm != null && lm.isProviderEnabled(LocationManager.GPS_PROVIDER); } catch (Throwable ignored) {}
        try { audioActive = am != null && am.isMusicActive(); } catch (Throwable ignored) {}

        int flags = (b.screenOn ? 1 : 0) | (wifiOn ? 2 : 0) | (wifiNet ? 4 : 0) | (cellNet ? 8 : 0)
                | (b.btOn ? 16 : 0) | (b.nfcOn ? 32 : 0) | (b.gpsOn ? 64 : 0)
                | (audioActive ? 128 : 0) | (isUnpluggedDischarging ? 256 : 0);

        asmIn[0] = vBatMv;
        asmIn[1] = (int) Math.max(0L, Math.min(200_000L, measuredTotalMw));
        asmIn[2] = flags;
        asmIn[3] = rawBr;
        asmIn[4] = b.cpuLoadPct;
        asmIn[5] = ppScreenOnMa;
        asmIn[6] = ppScreenFullMa;
        asmIn[7] = ppCpuActiveMa;
        asmIn[8] = ppWifiOnMa;
        asmIn[9] = ppWifiActiveMa;
        asmIn[10] = ppModemIdleMa;
        asmIn[11] = ppModemActiveMa;
        asmIn[12] = ppBtOnMa;
        asmIn[13] = ppGpsOnMa;
        asmIn[14] = ppAudioMa;
        asmIn[15] = calBaseMw;
        asmIn[16] = calScreenMw;
        asmIn[17] = calCount;

        if (NativeCore.estimateSubsystems(asmIn, asmOut)) {
            b.screenMw = asmOut[0];
            b.cpuMw = asmOut[1];
            b.modemMw = asmOut[2];
            b.wifiMw = asmOut[3];
            b.btMw = asmOut[4];
            b.nfcMw = asmOut[5];
            b.gpsSensorsMw = asmOut[6];
            b.otherMw = asmOut[7];
            b.totalMw = b.screenMw + b.cpuMw + b.modemMw + b.wifiMw + b.btMw + b.nfcMw + b.gpsSensorsMw + b.otherMw;
            if (asmOut[10] != calCount || asmOut[8] != calBaseMw || asmOut[9] != calScreenMw) {
                calBaseMw = asmOut[8];
                calScreenMw = asmOut[9];
                calCount = asmOut[10];
                long now = System.currentTimeMillis();
                if (now - lastCalSaveMs >= 15_000L) {
                    lastCalSaveMs = now;
                    RebornePrefs.saveCalibration(appCtx, calBaseMw, calScreenMw, calCount);
                }
            }
            b.calibrated = (calCount >= 3);
            return b;
        }

        // Compact fallback for non-ASM/ARMv7 ABIs
        float vBat = vBatMv / 1000f;
        float brN = rawBr / 255f;
        float brF = brN * (float) Math.sqrt(brN);
        float cF = (b.cpuLoadPct / 100f); cF *= cF;
        float eScr = b.screenOn ? ((ppScreenOnMa + ppScreenFullMa * brF) * vBat) : 0f;
        float eCpu = (60f + ppCpuActiveMa * (0.25f + 1.35f * cF)) * vBat * 0.65f;
        float eMod = (cellNet ? (ppModemIdleMa + ppModemActiveMa * 0.55f) : (ppModemIdleMa * 0.7f)) * vBat;
        float eWif = wifiNet ? (ppWifiOnMa + ppWifiActiveMa * 0.45f) * vBat : (wifiOn ? ppWifiOnMa * vBat : 0f);
        float eBt = b.btOn ? ppBtOnMa * vBat : 0f;
        float eNfc = b.nfcOn ? 18f * vBat : 0f;
        float eGps = b.gpsOn ? (ppGpsOnMa * 0.25f * vBat + 25f) : 22f;
        float eOth = (audioActive ? ppAudioMa * vBat : 0f) + (b.screenOn ? 180f : 55f);
        float rawTot = eScr + eCpu + eMod + eWif + eBt + eNfc + eGps + eOth;
        float tgt = measuredTotalMw > 0 ? measuredTotalMw : Math.max(250f, Math.min(12000f, rawTot));
        float sc = rawTot > 1f ? (tgt / rawTot) : 1f;
        b.screenMw = Math.round(eScr * sc);
        b.cpuMw = Math.round(eCpu * sc);
        b.modemMw = Math.round(eMod * sc);
        b.wifiMw = Math.round(eWif * sc);
        b.btMw = Math.round(eBt * sc);
        b.nfcMw = Math.round(eNfc * sc);
        b.gpsSensorsMw = Math.round(eGps * sc);
        long sub = b.screenMw + b.cpuMw + b.modemMw + b.wifiMw + b.btMw + b.nfcMw + b.gpsSensorsMw;
        b.otherMw = Math.max(0L, Math.round(tgt) - sub);
        b.totalMw = sub + b.otherMw;
        b.calibrated = (calCount >= 3);
        return b;
    }

    private int parseCpuStatDelta(String line) {
        if (line == null || !line.startsWith("cpu")) return -1;
        String[] parts = line.trim().split("\\s+");
        if (parts.length < 5) return -1;
        long total = 0L;
        long idle = 0L;
        for (int i = 1; i < parts.length && i <= 8; i++) {
            long v;
            try { v = Long.parseLong(parts[i]); } catch (Throwable t) { continue; }
            total += v;
            if (i == 4 || i == 5) idle += v; // idle + iowait
        }
        if (total <= 0L) return -1;
        long pt = prevCpuTotal;
        long pi = prevCpuIdle;
        prevCpuTotal = total;
        prevCpuIdle = idle;
        if (pt <= 0L || total <= pt) return lastRealCpuPct;
        long dTotal = total - pt;
        long dIdle = Math.max(0L, idle - pi);
        long dBusy = Math.max(0L, dTotal - dIdle);
        int pct = (int) Math.max(0L, Math.min(100L, (dBusy * 100L + dTotal / 2L) / dTotal));
        lastRealCpuPct = pct;
        return pct;
    }

    private static String readDirectProcStat() {
        try (java.io.BufferedReader br = new java.io.BufferedReader(new java.io.FileReader("/proc/stat"), 256)) {
            return br.readLine();
        } catch (Throwable ignored) {
            return null;
        }
    }

    private int readNormalizedFreqLoadPct() {
        long sumPct = 0L;
        int valid = 0;
        for (int i = 0; i < cpuCount; i++) {
            long cur = NativeCore.readSysfsLong("/sys/devices/system/cpu/cpu" + i + "/cpufreq/scaling_cur_freq");
            if (cur <= 0L || cur >= 10_000_000L) continue;
            long minF = cpuMinFreqKhz[i];
            long maxF = cpuMaxFreqKhz[i];
            long pct;
            if (maxF > minF + 50_000L) {
                pct = Math.max(0L, Math.min(100L, ((cur - minF) * 100L) / (maxF - minF)));
            } else if (maxF > 0L) {
                pct = Math.max(0L, Math.min(100L, (cur * 100L) / maxF));
            } else {
                continue;
            }
            sumPct += pct;
            valid++;
        }
        return valid > 0 ? (int) (sumPct / valid) : -1;
    }

    private int readCpuAvgMhz() {
        long sumKhz = 0L;
        int valid = 0;
        for (int i = 0; i < cpuCount; i++) {
            long f = NativeCore.readSysfsLong("/sys/devices/system/cpu/cpu" + i + "/cpufreq/scaling_cur_freq");
            if (f > 0L && f < 10_000_000L) {
                sumKhz += f;
                valid++;
            }
        }
        if (valid <= 0) return 0;
        long avgKhz = sumKhz / valid;
        return (int) ((avgKhz + 500L) / 1000L);
    }

    private int readDirectBacklightPct() {
        java.io.File blDir = new java.io.File("/sys/class/backlight");
        java.io.File[] dirs = blDir.listFiles();
        if (dirs == null) return -1;
        for (java.io.File d : dirs) {
            long cur = NativeCore.readSysfsLong(d.getAbsolutePath() + "/actual_brightness");
            if (cur == NativeCore.SYSFS_ERR || cur < 0) cur = NativeCore.readSysfsLong(d.getAbsolutePath() + "/brightness");
            long max = NativeCore.readSysfsLong(d.getAbsolutePath() + "/max_brightness");
            if (cur != NativeCore.SYSFS_ERR && max != NativeCore.SYSFS_ERR && cur >= 0 && max > 0) {
                int pct = (int) Math.min(100L, (cur * 100L + max / 2L) / max);
                return pct;
            }
        }
        return -1;
    }

    public static int readDirectGpuMhz() {
        long v = NativeCore.readSysfsLong("/sys/class/kgsl/kgsl-3d0/clock_mhz");
        if (v > 10L && v < 5000L) return (int) v;
        v = NativeCore.readSysfsLong("/sys/class/misc/mali0/device/cur_freq");
        if (v > 0L) return normalizeGpuMhz(v);
        v = NativeCore.readSysfsLong("/sys/kernel/gpu/gpu_clock");
        if (v > 0L) return normalizeGpuMhz(v);
        java.io.File dfRoot = new java.io.File("/sys/class/devfreq");
        java.io.File[] dirs = dfRoot.listFiles();
        if (dirs != null) {
            for (java.io.File d : dirs) {
                String n = d.getName().toLowerCase(java.util.Locale.US);
                if (!n.contains("gpu") && !n.contains("g3d") && !n.contains("mali") && !n.contains("pvr") && !n.contains("rgx")) continue;
                v = NativeCore.readSysfsLong(d.getAbsolutePath() + "/cur_freq");
                if (v > 0L) return normalizeGpuMhz(v);
            }
        }
        return 0;
    }

    public static int readDirectKgslBusyPct() {
        try (java.io.BufferedReader br = new java.io.BufferedReader(new java.io.FileReader("/sys/class/kgsl/kgsl-3d0/gpubusy"), 64)) {
            String line = br.readLine();
            if (line != null) {
                String[] p = line.trim().split("\\s+");
                if (p.length >= 2) {
                    long busy = Long.parseLong(p[0]);
                    long total = Long.parseLong(p[1]);
                    if (busy >= 0 && total > 0) return (int) Math.max(0L, Math.min(100L, (busy * 100L + total / 2L) / total));
                    if (busy == 0 && total == 0) return 0;
                }
            }
        } catch (Throwable ignored) {}
        try (java.io.BufferedReader br = new java.io.BufferedReader(new java.io.FileReader("/sys/kernel/gpu/gpu_busy"), 32)) {
            String line = br.readLine();
            if (line != null) {
                String s = line.replace("%", "").trim();
                if (!s.isEmpty()) return Math.max(0, Math.min(100, Integer.parseInt(s)));
            }
        } catch (Throwable ignored) {}
        return -1;
    }

    public static float readDirectGpuTempC() {
        try (java.io.BufferedReader br = new java.io.BufferedReader(new java.io.FileReader("/sys/kernel/gpu/gpu_tmu"), 32)) {
            String line = br.readLine();
            if (line != null) {
                float v = Float.parseFloat(line.trim());
                if (v > 5f && v < 140f) return v;
            }
        } catch (Throwable ignored) {}
        return Float.NaN;
    }

    private static int normalizeGpuMhz(long raw) {
        if (raw <= 0L) return 0;
        if (raw > 10_000_000L) return (int) ((raw + 500_000L) / 1_000_000L);
        if (raw > 10_000L) return (int) ((raw + 500L) / 1000L);
        return (int) raw;
    }

    private static double parseDouble(String s, double def) {
        if (s == null) return def;
        try { return Double.parseDouble(s.trim()); } catch (Throwable t) { return def; }
    }
}
