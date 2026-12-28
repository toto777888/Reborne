package com.reborn.power;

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
 *   adb shell 'CLASSPATH=$(pm path com.reborn.power | cut -d: -f2) setsid app_process / com.reborn.power.AdbServer </dev/null >/dev/null 2>&1 &'
 *
 * Improvements for rock-solid persistence & instant startup:
 * - Singleton PID file (/data/local/tmp/reborne_adb.pid) cleanly replaces any older daemon instance.
 * - Pre-warms hardware discovery in a background thread so TX_DISCOVER returns from RAM in <1 ms.
 * - Reuses cached power_supply directory list & 2 KB read buffer (near-zero GC & CPU).
 * - Actively verifies clientToken.pingBinder() so app restarts / updates reconnect in <1 s automatically.
 */
public final class AdbServer {
    public static final String DESC = "com.reborn.power.IAdbServer";
    public static final String METHOD_SEND_ADB = "sendAdbBinder";
    public static final String EXTRA_CLIENT_TOKEN = "reborn_client_token";
    public static final int TX_PING = 1;
    public static final int TX_DISCOVER = 2;
    public static final int TX_READ_LIVE = 3;
    public static final int TX_BATTERYSTATS = 4;

    private static final String AUTHORITY = "com.reborn.power.shizuku";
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
            "charge_stage", "charge_limit", "constant_charge_current", "constant_charge_voltage"};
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
    private static volatile boolean thermalPollInFlight = false;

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
        return sb.toString();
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

    private static String runDiscoverFull() {
        StringBuilder sb = new StringBuilder(2048);
        sb.append(runDiscoverFast());
        // Only query dumpsys batterystats --charged for learned capacity when sysfs charge_full is blocked by OEM SELinux!
        boolean needLearnedCap = !new File("/sys/class/power_supply/battery/charge_full").canRead();
        String learnedCmd = needLearnedCap
                ? "; LC=$(dumpsys batterystats --charged 2>/dev/null | grep -m1 -E 'Last learned battery capacity:|Estimated battery capacity:' | sed -E 's/[^0-9]*([0-9]+).*/\\1/'); [ -n \"$LC\" ] && echo \"@BAT_LEARNED_MAH:$LC\""
                : "";
        String pd = execShell(
                "for p in /sys/devices/platform/*/*/*/usb_power_delivery/pd* /sys/class/usb_power_delivery/pd*; do " +
                "  [ -d \"$p\" ] || continue; echo \"@PD_REV:$(cat \"$p/revision\" 2>/dev/null)\"; " +
                "  for cap in \"$p\"/source-capabilities/* \"$p\"/sink-capabilities/*; do " +
                "    [ -d \"$cap\" ] || continue; echo \"@PD_CAP:${cap##*/}|$(cat \"$cap/voltage\" 2>/dev/null)|$(cat \"$cap/maximum_current\" \"$cap/operational_current\" 2>/dev/null | head -n1)\"; " +
                "  done; done; " +
                "echo \"@SOC:$(getprop ro.soc.manufacturer 2>/dev/null) $(getprop ro.soc.model 2>/dev/null) $(getprop ro.board.platform 2>/dev/null)\"" +
                learnedCmd);
        sb.append(pd);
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
            // Refresh official ThermalHAL cooling devices & hot sensors asynchronously every 4s (0ms live latency!)
            if (!thermalPollInFlight && now - lastThermalPollMs >= 4_000L) {
                thermalPollInFlight = true;
                lastThermalPollMs = now;
                Thread tt = new Thread(() -> {
                    try {
                        cachedThermalBlock = queryThermalHal();
                    } finally {
                        thermalPollInFlight = false;
                    }
                }, "reborne-therm");
                tt.setDaemon(true);
                tt.start();
            }
            String tb = cachedThermalBlock;
            if (tb != null && !tb.isEmpty()) sharedSb.append(tb);
            return sharedSb.toString();
        }
    }

    private static String queryThermalHal() {
        return execShell(
                "dumpsys thermalservice 2>/dev/null|awk '" +
                "/Current temperatures from HAL:/{s=1;next}/Current cooling devices from HAL:/{s=2;next}/Temperature static/{s=0}" +
                "s==1&&/Temperature\\{/{v=$0;sub(/.*mValue=/,\"\",v);sub(/,.*/,\"\",v);f=v+0;t=$0;sub(/.*mType=/,\"\",t);sub(/,.*/,\"\",t);i=t+0;" +
                "n=$0;sub(/.*mName=/,\"\",n);sub(/,.*/,\"\",n);l=tolower(n);q=$0;sub(/.*mStatus=/,\"\",q);sub(/}.*/,\"\",q);u=q+0;" +
                "if(f>-30&&f<140){if(i==0||l~/^cpu|big|mid|little/){if(!hc||f>tc){tc=f;hc=1}}" +
                "else if(i==1||l~/gpu|g3d|kgsl/){if(!hg||f>tg){tg=f;hg=1}}" +
                "else if(i==9||l~/tpu|npu/){if(!ht||f>tt){tt=f;ht=1}}" +
                "else if(i==3||l~/skin/){if(!hs||f>ts){ts=f;hs=1}}" +
                "else if(l~/qi_therm|wlc|wireless/){tq=f;hq=1}" +
                "else if(l~/usb_pwr_therm2|cp_|pca946|charge_pump/){tp=f;hp=1}" +
                "else if(l~/usb_pwr_therm|chg|pmic|pm8|quiet_therm/){if(!hm||l~/usb_pwr_therm$/){tm=f;hm=1}}" +
                "else if(l~/disp_therm|display|panel/){td=f;hd=1}}" +
                "if(u>=1&&u>bs){bs=u;hot=n\" \"sprintf(\"%.1f\",f)\"°C\"}}" +
                "s==2&&/mType=1,/{v=$0;sub(/.*mValue=/,\"\",v);sub(/,.*/,\"\",v);n=$0;sub(/.*mName=/,\"\",n);sub(/,.*/,\"\",n);if(v+0>0)cl=cl?cl\",\"n\"=\"v:n\"=\"v}" +
                "END{if(cl)print \"@THERM_COOL:\"cl;if(hot)print \"@THERM_HOT:\"hot;c=\"\";" +
                "if(hc)c=c\"cpu=\"sprintf(\"%.1f\",tc)\",\";if(hg)c=c\"gpu=\"sprintf(\"%.1f\",tg)\",\";if(ht)c=c\"tpu=\"sprintf(\"%.1f\",tt)\",\";" +
                "if(hm)c=c\"pmic=\"sprintf(\"%.1f\",tm)\",\";if(hp)c=c\"pump=\"sprintf(\"%.1f\",tp)\",\";if(hq)c=c\"qi=\"sprintf(\"%.1f\",tq)\",\";" +
                "if(hs)c=c\"skin=\"sprintf(\"%.1f\",ts)\",\";if(hd)c=c\"disp=\"sprintf(\"%.1f\",td)\",\";if(c)print \"@THERM_CHIPS:\"c}'");
    }

    static final String BSTATS_CMD =
            "pm list packages -U 2>/dev/null;echo __BSTATS__;dumpsys batterystats --charged|awk '" +
            "/Estimated power use/{p=1}/All kernel wake|All partial wake|Per-PID/{p=0}" +
            "p&&/Capacity:|Global|^ {4,6}[a-zA-Z_]+:|UID |Uid |\\(on battery|\\(not on battery/{print}" +
            "/Total cpu time:/{for(i=1;i<=NF;i++){t=$i;sub(/^[us]=/,\"\",t);" +
            "if(t~/^[0-9]+d$/)s+=substr(t,1,length(t)-1)*86400;else if(t~/^[0-9]+h$/)s+=substr(t,1,length(t)-1)*3600;" +
            "else if(t~/^[0-9]+m$/)s+=substr(t,1,length(t)-1)*60;else if(t~/^[0-9]+s$/)s+=substr(t,1,length(t)-1);" +
            "else if(t~/^[0-9]+ms$/)s+=substr(t,1,length(t)-2)/1000}}END{if(s>0)printf \"@CPU_TIME_SEC:%.1f\\n\",s}'";

    private static String runBatteryStats() {
        return execShell(BSTATS_CMD);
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
