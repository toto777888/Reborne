package com.reborne.power;

import android.content.AttributionSource;
import android.os.Binder;
import android.os.Build;
import android.os.Bundle;
import android.os.IBinder;
import android.os.Looper;
import android.os.Parcel;
import android.os.Process;
import android.os.RemoteException;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStreamReader;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;

import moe.shizuku.api.BinderContainer;

/**
 * Standalone zero-Shizuku ADB privileged daemon (UID 2000 / shell).
 * Launched via:
 *   adb shell 'CLASSPATH=$(pm path com.reborne.power | cut -d: -f2) setsid app_process / com.reborne.power.AdbServer </dev/null >/dev/null 2>&1 &'
 *
 * Improvements for rock-solid persistence & instant startup:
 * - Singleton PID file (/data/local/tmp/reborne_adb.pid) cleanly replaces any older daemon instance.
 * - Pre-warms hardware discovery in a background thread so TX_DISCOVER returns from RAM in <1 ms.
 * - Reuses cached power_supply directory list & 2 KB read buffer (near-zero GC & CPU).
 * - Actively verifies clientToken.pingBinder() so app restarts / updates reconnect in <1 s automatically.
 */
public final class AdbServer {
    public static final String DESC = "com.reborne.power.IAdbServer";
    public static final String METHOD_SEND_ADB = "sendAdbBinder";
    public static final String EXTRA_CLIENT_TOKEN = "reborne_client_token";
    public static final int TX_PING = 1;
    public static final int TX_DISCOVER = 2;
    public static final int TX_READ_LIVE = 3;
    public static final int TX_BATTERYSTATS = 4;

    private static final String AUTHORITY = "com.reborne.power.shizuku";
    private static final String PID_FILE = "/data/local/tmp/reborne_adb.pid";

    private static volatile boolean clientAlive = false;
    private static volatile IBinder clientTokenRef = null;
    private static final Object lock = new Object();

    // Cached fast-path buffers & pre-cached File handles (zero File/StringBuilder allocs per live tick!)
    private static final Object readLock = new Object();
    private static final byte[] sharedBuf = new byte[2048];
    private static final StringBuilder sharedSb = new StringBuilder(4096);
    private static String[] cachedPsyNames = null;
    private static File[] cachedPsyUevents = null;
    private static final String[] BAT_KEYS = {"resistance", "resistance_avg", "charge_details", "charging_speed",
            "charge_stage", "charge_limit", "constant_charge_current", "constant_charge_voltage",
            "chg_temp", "batt_inbat_voltage_ocv", "batt_current_ua_now", "batt_current_ua_avg",
            "battery_cycle", "siop_level", "wc_tx_en", "wc_tx_vout", "wc_tx_iout"};
    private static final File[] BAT_FILES = new File[BAT_KEYS.length];
    private static final String[] USB_KEYS = {"real_type", "pd_active", "quick_charge_type"};
    private static final File[] USB_FILES = new File[USB_KEYS.length];
    private static final File USB_NON_COMP = new File("/sys/class/power_supply/usb/device/non_compliant_reasons");
    static {
        for (int i = 0; i < BAT_KEYS.length; i++) BAT_FILES[i] = new File("/sys/class/power_supply/battery", BAT_KEYS[i]);
        for (int i = 0; i < USB_KEYS.length; i++) USB_FILES[i] = new File("/sys/class/power_supply/usb", USB_KEYS[i]);
    }
    private static long cachedPsyScanMs = 0L;
    private static volatile String cachedDiscover = null;
    private static volatile String cachedThermalBlock = "";
    private static long lastThermalPollMs = 0L;
    private static long lastQsTilePollMs = 0L;
    private static volatile String cachedQsTileLine = "";
    private static volatile boolean thermalPollInFlight = false;
    private static final File F_GPU_TMU = new File("/sys/kernel/gpu/gpu_tmu");
    private static final File F_SEC_AP_T = new File("/sys/devices/virtual/sec/sec-ap-thermistor/temperature");
    private static final File F_GPU_GED = new File("/sys/kernel/ged/hal/gpu_utilization");
    private static final File F_RTX_V1 = new File("/sys/class/power_supply/wireless/tx_vout");
    private static final File F_RTX_V2 = new File("/sys/class/power_supply/wireless/voltage_now");
    private static final File F_RTX_I1 = new File("/sys/class/power_supply/wireless/tx_iout");
    private static final File F_RTX_I2 = new File("/sys/class/power_supply/wireless/current_now");
    private static final File F_RTX_P = new File("/sys/class/power_supply/wireless/tx_power");
    private static final File[] F_RTX_EN = {
            new File("/sys/class/power_supply/wireless/rtx"),
            new File("/sys/class/power_supply/wlc/rtx"),
            new File("/sys/class/qcom-battery/wls_tx_en"),
            new File("/sys/class/power_supply/wireless/reverse_chg_mode"),
            new File("/sys/class/power_supply/wireless/tx_enable"),
            new File("/sys/class/power_supply/wireless/tx_mode"),
            new File("/sys/class/power_supply/wireless/reverse_mode")
    };

    private static final Binder serviceBinder = new Binder() {
        @Override
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
            if (code == TX_PING) {
                data.enforceInterface(DESC);
                reply.writeNoException();
                reply.writeInt(Process.myUid());
                return true;
            } else if (code == TX_DISCOVER) {
                data.enforceInterface(DESC);
                reply.writeNoException();
                String d = cachedDiscover;
                reply.writeString(d != null ? d : runDiscoverFast());
                return true;
            } else if (code == TX_READ_LIVE) {
                data.enforceInterface(DESC);
                reply.writeNoException();
                reply.writeString(runReadLive());
                return true;
            } else if (code == TX_BATTERYSTATS) {
                data.enforceInterface(DESC);
                reply.writeNoException();
                reply.writeString(runBatteryStats());
                return true;
            }
            return super.onTransact(code, data, reply, flags);
        }
    };

    public static void main(String[] args) {
        try {
            enforceSingletonPid();
            Looper.prepareMainLooper();

            // Pre-warm full hardware + PD discovery asynchronously (never blocks first app launch!)
            Thread discThread = new Thread(() -> {
                try { cachedDiscover = runDiscoverFull(); } catch (Throwable ignored) {}
            }, "reborne-adb-disc");
            discThread.setDaemon(true);
            discThread.start();

            Thread t = new Thread(AdbServer::pushLoop, "reborne-adb-push");
            t.setDaemon(false);
            t.start();
            Looper.loop();
        } catch (Throwable t) {
            System.err.println("AdbServer fatal: " + t);
        }
    }

    private static void enforceSingletonPid() {
        int myPid = Process.myPid();
        File f = new File(PID_FILE);
        try {
            String old = readFirstLine(f);
            if (!old.isEmpty()) {
                int oldPid = Integer.parseInt(old);
                if (oldPid > 1 && oldPid != myPid) {
                    Process.killProcess(oldPid);
                }
            }
        } catch (Throwable ignored) {}
        try (FileOutputStream fos = new FileOutputStream(f, false)) {
            fos.write(String.valueOf(myPid).getBytes(StandardCharsets.US_ASCII));
        } catch (Throwable ignored) {}
    }

    private static void pushLoop() {
        boolean loggedErr = false;
        while (true) {
            // Actively verify existing client binder is still alive (handles app freeze/update/restart!)
            if (clientAlive) {
                IBinder tok = clientTokenRef;
                if (tok == null || !tok.pingBinder()) {
                    clientAlive = false;
                    clientTokenRef = null;
                }
            }
            if (!clientAlive) {
                try {
                    Bundle b = new Bundle();
                    b.putParcelable(ShizukuBridge.EXTRA_BINDER, new BinderContainer(serviceBinder));
                    Bundle rep = callProvider(b);
                    if (rep != null) {
                        rep.setClassLoader(BinderContainer.class.getClassLoader());
                        BinderContainer token = rep.getParcelable(EXTRA_CLIENT_TOKEN);
                        if (token != null && token.binder != null && token.binder.pingBinder()) {
                            final IBinder tok = token.binder;
                            clientTokenRef = tok;
                            clientAlive = true;
                            loggedErr = false;
                            System.out.println("Reborne AdbServer connected (UID " + Process.myUid() + ")");
                            tok.linkToDeath(() -> {
                                if (clientTokenRef == tok) {
                                    clientAlive = false;
                                    clientTokenRef = null;
                                    synchronized (lock) { lock.notifyAll(); }
                                }
                            }, 0);
                        }
                    }
                } catch (Throwable t) {
                    if (!loggedErr) {
                        loggedErr = true;
                        System.err.println("AdbServer push err: " + t);
                    }
                }
            }
            synchronized (lock) {
                try {
                    lock.wait(clientAlive ? 2_000L : 800L);
                } catch (InterruptedException ignored) {}
            }
        }
    }

    private static Bundle callProvider(Bundle extras) throws Exception {
        String callingPkg = (Process.myUid() == 0) ? "android" : "com.android.shell";
        Class<?> amCls = Class.forName("android.app.ActivityManager");
        Object am = amCls.getMethod("getService").invoke(null);
        IBinder token = new Binder();

        Object holder = null;
        try {
            Method m = am.getClass().getMethod("getContentProviderExternal",
                    String.class, int.class, IBinder.class, String.class);
            holder = m.invoke(am, AUTHORITY, 0, token, "reborne");
        } catch (NoSuchMethodException e) {
            Method m = am.getClass().getMethod("getContentProviderExternal",
                    String.class, int.class, IBinder.class);
            holder = m.invoke(am, AUTHORITY, 0, token);
        }
        if (holder == null) return null;

        Object provider = holder.getClass().getField("provider").get(holder);
        if (provider == null) return null;

        try {
            if (Build.VERSION.SDK_INT >= 31) {
                AttributionSource attr = new AttributionSource.Builder(Process.myUid())
                        .setPackageName(callingPkg)
                        .build();
                Method callM = provider.getClass().getMethod("call",
                        AttributionSource.class, String.class, String.class, String.class, Bundle.class);
                return (Bundle) callM.invoke(provider, attr, AUTHORITY, METHOD_SEND_ADB, null, extras);
            } else if (Build.VERSION.SDK_INT >= 30) {
                Method callM = provider.getClass().getMethod("call",
                        String.class, String.class, String.class, String.class, String.class, Bundle.class);
                return (Bundle) callM.invoke(provider, callingPkg, null, AUTHORITY, METHOD_SEND_ADB, null, extras);
            } else if (Build.VERSION.SDK_INT >= 29) {
                Method callM = provider.getClass().getMethod("call",
                        String.class, String.class, String.class, String.class, Bundle.class);
                return (Bundle) callM.invoke(provider, callingPkg, AUTHORITY, METHOD_SEND_ADB, null, extras);
            } else {
                Method callM = provider.getClass().getMethod("call",
                        String.class, String.class, String.class, Bundle.class);
                return (Bundle) callM.invoke(provider, callingPkg, METHOD_SEND_ADB, null, extras);
            }
        } finally {
            try {
                am.getClass().getMethod("removeContentProviderExternalAsUser",
                        String.class, IBinder.class, int.class).invoke(am, AUTHORITY, token, 0);
            } catch (Throwable ignored) {
                try {
                    am.getClass().getMethod("removeContentProviderExternal",
                            String.class, IBinder.class).invoke(am, AUTHORITY, token);
                } catch (Throwable ignored2) {}
            }
        }
    }

    // ---- Direct UID 2000 sysfs readers (zero sh fork on live ticks!) ----

    private static String runDiscoverFast() {
        StringBuilder sb = new StringBuilder(1024);
        File psyRoot = new File("/sys/class/power_supply");
        File[] dirs = psyRoot.listFiles();
        if (dirs != null) {
            for (File d : dirs) {
                String name = d.getName();
                String real = "";
                try {
                    real = java.nio.file.Files.readSymbolicLink(d.toPath()).toString();
                } catch (Throwable t) {
                    try { real = d.getCanonicalPath(); } catch (Throwable ignored) {}
                }
                String devName = readFirstLine(new File(d, "device/name"));
                String modalias = readFirstLine(new File(d, "device/modalias"));
                // If sysfs target dir is SELinux-blocked (e.g. Pixel wireless/P9412), resolve IC model from /proc/device-tree via symlink bus+addr!
                if (devName.isEmpty() && modalias.isEmpty() && !real.isEmpty()) {
                    devName = resolveDtChipFromPath(real);
                }
                sb.append("@CHIP:").append(name).append('|').append(real)
                        .append('|').append(devName).append('|').append(modalias).append('\n');
            }
        }
        // Universal bound I2C, platform & SPMI driver scan (works even when /sys/class/power_supply is SELinux-blocked!)
        scanBoundDrivers(sb, "/sys/bus/i2c/drivers", "i2c");
        scanBoundDrivers(sb, "/sys/bus/platform/drivers", "plat");
        scanBoundDrivers(sb, "/sys/bus/spmi/drivers", "spmi");
        if (new File("/sys/class/qcom-battery/charge_pump_enable").exists()) sb.append("@QCOM_BAT:pump\n");
        if (new File("/sys/class/qcom-battery/wls_en").exists()) sb.append("@QCOM_BAT:wls\n");
        String[] cycPaths = {
                "/sys/class/power_supply/battery/cycle_count",
                "/sys/class/power_supply/battery/battery_cycle",
                "/sys/class/power_supply/battery/batt_cycle",
                "/sys/class/power_supply/battery/fg_cycle",
                "/sys/class/power_supply/bms/cycle_count",
                "/sys/class/power_supply/maxfg/cycle_count"
        };
        for (String cp : cycPaths) {
            String cv = readFirstLine(new File(cp));
            if (!cv.isEmpty() && !cv.equals("0")) {
                sb.append("@BAT_CYCLE:").append(cv).append('\n');
                break;
            }
        }
        String asoc = readFirstLine(new File("/sys/class/power_supply/battery/fg_asoc"));
        if (!asoc.isEmpty() && !asoc.equals("0")) sb.append("@BAT_ASOC:").append(asoc).append('\n');
        File[] bls = new File("/sys/class/backlight").listFiles();
        if (bls != null && bls.length > 0) {
            String bp = "";
            try { bp = bls[0].getCanonicalPath(); } catch (Throwable ignored) {}
            sb.append("@BL_NAME:").append(bls[0].getName()).append('|').append(bp).append('\n');
        }
        return sb.toString();
    }

    private static void scanBoundDrivers(StringBuilder sb, String dirPath, String busTag) {
        File[] drvs = new File(dirPath).listFiles();
        if (drvs == null) return;
        boolean isI2c = "i2c".equals(busTag);
        for (File drv : drvs) {
            String dn = drv.getName();
            String low = dn.toLowerCase(java.util.Locale.US);
            if (!isPowerDriverName(low)) continue;
            File[] children = drv.listFiles();
            if (children == null) continue;
            boolean multiChild = low.equals("qcom-spmi-gpio") || low.equals("spmi-temp-alarm")
                    || low.equals("bcl_pmic5") || low.equals("qpnp-amoled-regulator")
                    || low.equals("rtc-pm8xxx") || low.equals("qcom-spmi-adc5");
            int emitted = 0;
            for (File ch : children) {
                String cn = ch.getName();
                if ("bind".equals(cn) || "unbind".equals(cn) || "uevent".equals(cn) || "module".equals(cn)) continue;
                if (isI2c && !cn.matches("\\d+-[0-9a-fA-F]{4}")) continue;
                String real = "";
                try { real = ch.getCanonicalPath(); } catch (Throwable ignored) {}
                sb.append("@DRV:").append(busTag).append('|').append(dn).append('|').append(cn)
                        .append('|').append(real).append('\n');
                emitted++;
                if (!multiChild || emitted >= 8) break;
            }
        }
    }

    static boolean hasAny(String s, String csv) {
        int i = 0, len = csv.length();
        while (i < len) {
            int c = csv.indexOf(',', i);
            if (c < 0) c = len;
            if (c > i && s.contains(csv.substring(i, c))) return true;
            i = c + 1;
        }
        return false;
    }

    private static boolean isPowerDriverName(String low) {
        return hasAny(low, "chg,charg,fgu,fuel,gauge,pmic,typec,tcpc,usbpd,afc,wlc,wireless,pump,sgm415,bq25,bq24,bq27,sy697,upm69,upm67,eta69,fan540,rt94,rt975,rt171,hl70,hl71,mp27,sc85,sc898,ln800,nu21,nu16,pca946,max77,max17,s2mu,s2mp,s2mg,s2asl,s2miw,sm57,sm54,sm56,smb1,mt63,cw201,cw221,lc709,fusb30,ptn51,tusb32,husb31,wusb38,p941,p922,p938,stwlc,cps40,sc27xx-reg,sc27xx-pd,sc2730,cpudvfs,ocp813,tps651,sm5109,rt4801,ktz886,lm369,lm362,fan535,syr82,syr83,qcom_rpmh,rpmh-reg,s2dos,pm8550,pm8450,pm8350,pmk8350,wled,oled,exynos-dsim,drmdsim,mdss-dsi,mtk_disp,sprd-dpu,msm-dsi,ucsi,qti_battery_charger,qcom-spmi-gpio,spmi-temp-alarm,bcl_pmic5,rtc-pm8xxx,qcom-spmi-adc5,amoled");
    }

    private static String resolveDtChipFromPath(String path) {
        // Example path: ../../devices/platform/10970000.hsi2c/i2c-8/8-003c/power_supply/wireless
        String platHex = "";
        String i2cHex = "";
        for (String seg : path.split("/")) {
            int dot = seg.indexOf('.');
            if (dot >= 6 && dot <= 10 && seg.substring(0, dot).matches("[0-9a-fA-F]+")) {
                platHex = seg.substring(0, dot).toLowerCase(java.util.Locale.US);
            } else if (seg.matches("\\d+-[0-9a-fA-F]{4}")) {
                i2cHex = seg.substring(seg.indexOf('-') + 1).replaceFirst("^0+", "").toLowerCase(java.util.Locale.US);
            }
        }
        if (platHex.isEmpty() || i2cHex.isEmpty()) return "";
        String[] dtRoots = {"/proc/device-tree", "/proc/device-tree/soc"};
        for (String rootPath : dtRoots) {
            File root = new File(rootPath);
            File[] buses = root.listFiles();
            if (buses == null) continue;
            for (File b : buses) {
                String bn = b.getName().toLowerCase(java.util.Locale.US);
                if (bn.endsWith("@" + platHex)) {
                    File[] nodes = b.listFiles();
                    if (nodes == null) continue;
                    for (File n : nodes) {
                        String nn = n.getName();
                        int at = nn.indexOf('@');
                        if (at > 0 && nn.substring(at + 1).equalsIgnoreCase(i2cHex)) {
                            return nn.substring(0, at);
                        }
                    }
                }
            }
        }
        return "";
    }

    static String pdCapCmd() {
        return "for p in /sys/devices/platform/*/*/*/usb_power_delivery/pd* /sys/class/usb_power_delivery/pd*;do " +
                "[ -d \"$p\" ]||continue;echo \"@PD_REV:$(cat \"$p/revision\" 2>/dev/null)\";" +
                "for k in \"$p\"/source-capabilities/* \"$p\"/sink-capabilities/*;do " +
                "[ -d \"$k\" ]||continue;echo \"@PD_CAP:${k##*/}|$(cat \"$k/voltage\" 2>/dev/null)|$(cat \"$k/maximum_current\" \"$k/operational_current\" 2>/dev/null|head -n1)\";done;done;" +
                "echo \"@SOC:$(getprop ro.soc.manufacturer 2>/dev/null) $(getprop ro.soc.model 2>/dev/null) $(getprop ro.board.platform 2>/dev/null)\"";
    }

    static String learnedCapCmd() {
        return "LC=$(dumpsys batterystats --charged 2>/dev/null|grep -m1 -E 'Last learned|Estimated battery capacity:'|sed -E 's/[^0-9]*([0-9]+).*/\\1/')&&[ -n \"$LC\" ]&&echo \"@BAT_LEARNED_MAH:$LC\"";
    }

    private static String runDiscoverFull() {
        StringBuilder sb = new StringBuilder(2048);
        sb.append(runDiscoverFast());
        // Only query dumpsys batterystats --charged for learned capacity when sysfs charge_full is blocked by OEM SELinux!
        boolean needLearnedCap = !new File("/sys/class/power_supply/battery/charge_full").canRead();
        sb.append(execShell(pdCapCmd() + (needLearnedCap ? (";" + learnedCapCmd()) : "")));
        return sb.toString();
    }

    private static String runReadLive() {
        synchronized (readLock) {
            sharedSb.setLength(0);
            sharedSb.append("@ADB_OK:1\n");
            long now = System.currentTimeMillis();
            if (cachedPsyUevents == null || now - cachedPsyScanMs > 60_000L) {
                File[] dirs = new File("/sys/class/power_supply").listFiles();
                if (dirs != null) {
                    java.util.ArrayList<String> names = new java.util.ArrayList<>(dirs.length);
                    java.util.ArrayList<File> files = new java.util.ArrayList<>(dirs.length);
                    for (File d : dirs) {
                        File ue = new File(d, "uevent");
                        if (ue.canRead()) {
                            names.add(d.getName());
                            files.add(ue);
                        }
                    }
                    cachedPsyNames = names.toArray(new String[0]);
                    cachedPsyUevents = files.toArray(new File[0]);
                } else {
                    cachedPsyNames = new String[0];
                    cachedPsyUevents = new File[0];
                }
                cachedPsyScanMs = now;
            }
            int psyRead = 0;
            for (int i = 0; i < cachedPsyUevents.length; i++) {
                String txt = readFileSmallLocked(cachedPsyUevents[i]);
                if (!txt.isEmpty()) {
                    sharedSb.append("@PSY:").append(cachedPsyNames[i]).append('\n').append(txt);
                    if (!txt.endsWith("\n")) sharedSb.append('\n');
                    psyRead++;
                }
            }
            if (psyRead > 0) {
                for (int i = 0; i < BAT_FILES.length; i++) {
                    String v = readFirstLineLocked(BAT_FILES[i]);
                    if (!v.isEmpty()) sharedSb.append("@BAT_").append(BAT_KEYS[i]).append(':').append(v).append('\n');
                }
                for (int i = 0; i < USB_FILES.length; i++) {
                    String v = readFirstLineLocked(USB_FILES[i]);
                    if (!v.isEmpty()) sharedSb.append("@USB_").append(USB_KEYS[i]).append(':').append(v).append('\n');
                }
                String nc = readFirstLineLocked(USB_NON_COMP);
                if (!nc.isEmpty()) sharedSb.append("@USB_non_compliant:").append(nc).append('\n');
            }
            // Real kernel /proc/stat CPU utilization + hardware backlight + GPU devfreq (zero fork!)
            String cpuStat = readFirstLineLocked(new File("/proc/stat"));
            if (cpuStat.startsWith("cpu")) sharedSb.append("@CPU_STAT:").append(cpuStat).append('\n');
            File blRoot = new File("/sys/class/backlight");
            File[] blDirs = blRoot.listFiles();
            if (blDirs != null) {
                for (File bl : blDirs) {
                    String bCur = readFirstLineLocked(new File(bl, "actual_brightness"));
                    if (bCur.isEmpty()) bCur = readFirstLineLocked(new File(bl, "brightness"));
                    String bMax = readFirstLineLocked(new File(bl, "max_brightness"));
                    if (!bCur.isEmpty() && !bMax.isEmpty()) {
                        sharedSb.append("@BL:").append(bCur).append('|').append(bMax).append('\n');
                        break;
                    }
                }
            }
            File kgslClk = new File("/sys/class/kgsl/kgsl-3d0/clock_mhz");
            File kgslBusy = new File("/sys/class/kgsl/kgsl-3d0/gpubusy");
            File maliCur = new File("/sys/class/misc/mali0/device/cur_freq");
            File exyGpu = new File("/sys/kernel/gpu/gpu_clock");
            if (kgslClk.canRead()) {
                sharedSb.append("@GPU_M:")
                        .append(readFirstLineLocked(kgslClk)).append('|')
                        .append(readFirstLineLocked(new File("/sys/class/kgsl/kgsl-3d0/max_clock_mhz"))).append('|')
                        .append(readFirstLineLocked(new File("/sys/class/kgsl/kgsl-3d0/gpu_busy_percentage"))).append('\n');
            } else if (kgslBusy.canRead()) {
                sharedSb.append("@GPU_KGSL_BUSY:")
                        .append(readFirstLineLocked(kgslBusy)).append('|')
                        .append(readFirstLineLocked(new File("/sys/class/kgsl/kgsl-3d0/max_gpuclk"))).append('\n');
            } else if (maliCur.canRead()) {
                File mDir = maliCur.getParentFile();
                String u = readFirstLineLocked(new File(mDir, "utilization"));
                if (u.isEmpty()) u = readFirstLineLocked(new File(mDir, "gpu_busy_percentage"));
                if (u.isEmpty()) u = readFirstLineLocked(new File(mDir, "load"));
                if (u.isEmpty()) u = readFirstLineLocked(new File(mDir, "busy"));
                String mn = readFirstLineLocked(new File(mDir, "min_freq"));
                if (mn.isEmpty()) mn = readFirstLineLocked(new File(mDir, "hint_min_freq"));
                sharedSb.append("@GPU_H:")
                        .append(readFirstLineLocked(maliCur)).append('|')
                        .append(readFirstLineLocked(new File(mDir, "max_freq"))).append('|')
                        .append(u).append('|').append(mn).append('\n');
                appendGpuTransStatLocked(new File(mDir, "trans_stat"));
            } else if (exyGpu.canRead()) {
                sharedSb.append("@GPU_H:")
                        .append(readFirstLineLocked(exyGpu)).append('|')
                        .append(readFirstLineLocked(new File("/sys/kernel/gpu/gpu_max_clock"))).append('|')
                        .append(readFirstLineLocked(new File("/sys/kernel/gpu/gpu_busy"))).append('|')
                        .append(readFirstLineLocked(new File("/sys/kernel/gpu/gpu_min_clock"))).append('\n');
            } else {
                File dfRoot = new File("/sys/class/devfreq");
                File[] dfDirs = dfRoot.listFiles();
                if (dfDirs != null) {
                    for (File g : dfDirs) {
                        String gn = g.getName().toLowerCase(java.util.Locale.US);
                        if (!gn.contains("gpu") && !gn.contains("g3d") && !gn.contains("mali")
                                && !gn.contains("pvr") && !gn.contains("rgx") && !gn.contains("gpufreq")) continue;
                        File cf = new File(g, "cur_freq");
                        if (!cf.canRead()) continue;
                        String u = readFirstLineLocked(new File(g, "device/utilization"));
                        if (u.isEmpty()) u = readFirstLineLocked(new File(g, "utilization"));
                        if (u.isEmpty()) u = readFirstLineLocked(new File(g, "gpu_busy_percentage"));
                        sharedSb.append("@GPU_H:")
                                .append(readFirstLineLocked(cf)).append('|')
                                .append(readFirstLineLocked(new File(g, "max_freq"))).append('|')
                                .append(u).append('|')
                                .append(readFirstLineLocked(new File(g, "min_freq"))).append('\n');
                        appendGpuTransStatLocked(new File(g, "trans_stat"));
                        break;
                    }
                }
            }
            String gpuTmu = readFirstLineLocked(F_GPU_TMU);
            if (!gpuTmu.isEmpty()) sharedSb.append("@GPU_TMU:").append(gpuTmu).append('\n');
            String secApT = readFirstLineLocked(F_SEC_AP_T);
            if (!secApT.isEmpty()) sharedSb.append("@CPU_SEC_T:").append(secApT).append('\n');
            // Reverse wireless charging (Qi TX / Battery Share / PowerShare) direct sysfs sensors (0 fork, 0 alloc!)
            for (File rf : F_RTX_EN) {
                String rv = readFirstLineLocked(rf);
                if (!rv.isEmpty() && !"0".equals(rv)) {
                    sharedSb.append("@WLC_RTX:").append(rv).append('\n');
                    String tv = readFirstLineLocked(F_RTX_V1);
                    if (tv.isEmpty()) tv = readFirstLineLocked(F_RTX_V2);
                    String ti = readFirstLineLocked(F_RTX_I1);
                    if (ti.isEmpty()) ti = readFirstLineLocked(F_RTX_I2);
                    String tp = readFirstLineLocked(F_RTX_P);
                    if (!tv.isEmpty()) sharedSb.append("@WLC_RTX_V:").append(tv).append('\n');
                    if (!ti.isEmpty()) sharedSb.append("@WLC_RTX_I:").append(ti).append('\n');
                    if (!tp.isEmpty()) sharedSb.append("@WLC_RTX_P:").append(tp).append('\n');
                    break;
                }
            }
            String ged = readFirstLineLocked(F_GPU_GED);
            if (!ged.isEmpty()) sharedSb.append("@GPU_GED:").append(ged).append('\n');
            // Refresh ThermalHAL asynchronously every 10s (3.3x fewer process forks -> huge CPU/power win!)
            if (!thermalPollInFlight && now - lastThermalPollMs >= 10_000L) {
                thermalPollInFlight = true;
                lastThermalPollMs = now;
                final boolean withQs = (now - lastQsTilePollMs >= 20_000L);
                if (withQs) lastQsTilePollMs = now;
                Thread tt = new Thread(() -> {
                    try {
                        String raw = execShell(withQs ? thermCmdWithQs() : thermCmd());
                        if (withQs) {
                            int idx = raw.indexOf("@WLC_RTX_TILE:");
                            cachedQsTileLine = (idx >= 0) ? "@WLC_RTX_TILE:1\n" : "";
                            cachedThermalBlock = (idx >= 0) ? raw.substring(0, idx) : raw;
                        } else {
                            cachedThermalBlock = raw;
                        }
                    } finally {
                        thermalPollInFlight = false;
                    }
                }, "reborne-therm");
                tt.setDaemon(true);
                tt.start();
            }
            String tb = cachedThermalBlock;
            if (tb != null && !tb.isEmpty()) sharedSb.append(tb);
            String qt = cachedQsTileLine;
            if (qt != null && !qt.isEmpty()) sharedSb.append(qt);
            return sharedSb.toString();
        }
    }

    static String thermCmdWithQs() {
        return thermCmd() + "; " +
            "RTX=$(dumpsys activity service com.android.systemui/com.android.systemui.SystemUIService QSTileHost 2>/dev/null|grep -iE 'BatteryShare|PowerShare|Reverse.*Tile|WlcTx'|grep -E 'state=2|value=true'|head -n1);[ -n \"$RTX\" ]&&echo \"@WLC_RTX_TILE:1\"";
    }

    static String thermCmd() {
        return "dumpsys thermalservice 2>/dev/null|awk '" +
            "/Current temperatures from HAL:/{s=1;buf=\"\";next}/Current cooling devices from HAL:/{s=2;buf=\"\";next}/Temperature static/{s=0;buf=\"\"}" +
            "s==1{gsub(/\\r/,\"\");if(/Temperature\\{/){buf=$0}else if(buf!=\"\"){buf=buf $0}" +
            "if(buf!=\"\" && buf~/}/){" +
            "v=buf;sub(/.*mValue=/,\"\",v);sub(/,.*/,\"\",v);f=v+0;" +
            "t=buf;sub(/.*mType=/,\"\",t);sub(/,.*/,\"\",t);i=t+0;" +
            "n=buf;sub(/.*mName=/,\"\",n);sub(/,.*/,\"\",n);gsub(/^[ \\t]+|[ \\t]+$/,\"\",n);l=tolower(n);" +
            "q=buf;sub(/.*mStatus=/,\"\",q);sub(/}.*/,\"\",q);u=q+0;buf=\"\";" +
            "if(f>-30&&f<140){" +
            "if(i==0||l~/^cpu|cputop|cluster[0-9]|big|mid|little|soc-thm|ank[0-9]|prometheus/){if(!hc||f>tc){tc=f;hc=1}}" +
            "else if(i==1||l~/gpu|g3d|kgsl/){if(!hg||f>tg){tg=f;hg=1}}" +
            "else if(i==9||l~/tpu|npu/){if(!ht||f>tt){tt=f;ht=1}}" +
            "else if(i==3||l~/skin|board-thm/){if(!hs||f>ts){ts=f;hs=1}}" +
            "else if(l~/qi_therm|wlc|wireless/){tq=f;hq=1}" +
            "else if(l~/usb_pwr_therm2|cp_|pca946|charge_pump/){tp=f;hp=1}" +
            "else if(l~/usb_pwr_therm|chg|pmic|pm8|quiet_therm|usb-thm/){if(!hm||l~/chg|usb_pwr_therm$/){tm=f;hm=1}}" +
            "else if(l~/disp_therm|display|panel/){td=f;hd=1}}" +
            "if(u>=1&&u>bs){bs=u;hot=n\" \"sprintf(\"%.1f\",f)\"°C\"}}}" +
            "s==2&&/mType=1,/{v=$0;sub(/.*mValue=/,\"\",v);sub(/,.*/,\"\",v);n=$0;sub(/.*mName=/,\"\",n);sub(/,.*/,\"\",n);if(v+0>0)cl=cl?cl\",\"n\"=\"v:n\"=\"v}" +
            "END{if(cl)print \"@THERM_COOL:\"cl;if(hot)print \"@THERM_HOT:\"hot;c=\"\";" +
            "if(hc)c=c\"cpu=\"sprintf(\"%.1f\",tc)\",\";if(hg)c=c\"gpu=\"sprintf(\"%.1f\",tg)\",\";if(ht)c=c\"tpu=\"sprintf(\"%.1f\",tt)\",\";" +
            "if(hm)c=c\"pmic=\"sprintf(\"%.1f\",tm)\",\";if(hp)c=c\"pump=\"sprintf(\"%.1f\",tp)\",\";if(hq)c=c\"qi=\"sprintf(\"%.1f\",tq)\",\";" +
            "if(hs)c=c\"skin=\"sprintf(\"%.1f\",ts)\",\";if(hd)c=c\"disp=\"sprintf(\"%.1f\",td)\",\";if(c)print \"@THERM_CHIPS:\"c}'; " +
            "DB=$(dumpsys display 2>/dev/null|grep -m1 -E 'Display Brightness=|mBrightnessState=|mScreenBrightness='|sed -E 's/.*(Display Brightness|mBrightnessState|mScreenBrightness)=([0-9.]+).*/\\2/');[ -n \"$DB\" ]&&echo \"@BL_DISP:$DB\"";
    }

    private static String queryThermalHal() {
        return execShell(thermCmd());
    }

    static String bstatsCmd() {
        return "pm list packages -U 2>/dev/null;echo __BSTATS__;dumpsys batterystats --charged|awk '" +
            "/Estimated power use/{p=1}/All kernel wake|All partial wake|Per-PID/{p=0}" +
            "p&&/Capacity:|Global|^ {4,6}[a-zA-Z_]+:|UID |Uid |^ {6}[a-zA-Z_]+=.|\\(on battery|\\(not on battery/{print}" +
            "/Total cpu time:/{for(i=1;i<=NF;i++){t=$i;sub(/^[us]=/,\"\",t);" +
            "if(t~/^[0-9]+d$/)s+=substr(t,1,length(t)-1)*86400;else if(t~/^[0-9]+h$/)s+=substr(t,1,length(t)-1)*3600;" +
            "else if(t~/^[0-9]+m$/)s+=substr(t,1,length(t)-1)*60;else if(t~/^[0-9]+s$/)s+=substr(t,1,length(t)-1);" +
            "else if(t~/^[0-9]+ms$/)s+=substr(t,1,length(t)-2)/1000}}END{if(s>0)printf \"@CPU_TIME_SEC:%.1f\\n\",s}'";
    }

    private static String runBatteryStats() {
        return execShell(bstatsCmd());
    }

    private static String readFirstLine(File f) {
        synchronized (readLock) { return readFirstLineLocked(f); }
    }

    private static String readFirstLineLocked(File f) {
        if (!f.canRead()) return "";
        try (FileInputStream fis = new FileInputStream(f)) {
            int n = fis.read(sharedBuf, 0, 256);
            if (n <= 0) return "";
            int end = n;
            for (int i = 0; i < n; i++) {
                if (sharedBuf[i] == '\n' || sharedBuf[i] == '\r') { end = i; break; }
            }
            return new String(sharedBuf, 0, end, StandardCharsets.US_ASCII).trim();
        } catch (Throwable t) {
            return "";
        }
    }

    private static void appendGpuTransStatLocked(File f) {
        String txt = readFileSmallLocked(f);
        if (txt.isEmpty()) return;
        StringBuilder ts = new StringBuilder(128);
        int start = 0, len = txt.length();
        while (start < len) {
            int nl = txt.indexOf('\n', start);
            if (nl < 0) nl = len;
            String line = txt.substring(start, nl).trim();
            start = nl + 1;
            int col = line.indexOf(':');
            if (col <= 0) continue;
            String fStr = line.substring(0, col).replace("*", "").trim();
            if (fStr.isEmpty() || !Character.isDigit(fStr.charAt(0))) continue;
            int lastSp = line.lastIndexOf(' ');
            int lastTab = line.lastIndexOf('\t');
            int sep = Math.max(lastSp, lastTab);
            if (sep <= col) continue;
            String tStr = line.substring(sep + 1).trim();
            if (!tStr.isEmpty() && Character.isDigit(tStr.charAt(0))) {
                ts.append(fStr).append(':').append(tStr).append(',');
            }
        }
        if (ts.length() > 0) sharedSb.append("@GPU_TS:").append(ts).append('\n');
    }

    private static String readFileSmallLocked(File f) {
        if (!f.canRead()) return "";
        try (FileInputStream fis = new FileInputStream(f)) {
            int n = fis.read(sharedBuf, 0, sharedBuf.length);
            return n > 0 ? new String(sharedBuf, 0, n, StandardCharsets.US_ASCII) : "";
        } catch (Throwable t) {
            return "";
        }
    }

    private static String execShell(String cmd) {
        StringBuilder sb = new StringBuilder(2048);
        java.lang.Process p = null;
        try {
            p = new ProcessBuilder("sh", "-c", cmd).start();
            try (BufferedReader br = new BufferedReader(new InputStreamReader(p.getInputStream(), StandardCharsets.UTF_8), 4096)) {
                String line;
                while ((line = br.readLine()) != null) {
                    sb.append(line).append('\n');
                    if (sb.length() > 131072) break;
                }
            }
        } catch (Throwable ignored) {
        } finally {
            if (p != null) { try { p.destroy(); } catch (Throwable ignored) {} }
        }
        return sb.toString();
    }
}
