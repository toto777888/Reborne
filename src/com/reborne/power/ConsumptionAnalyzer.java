package com.reborne.power;

import android.app.AppOpsManager;
import android.app.usage.UsageStats;
import android.app.usage.UsageStatsManager;
import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.os.Process;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Detailed subsystem & per-app consumption analyzer.
 * - With Shizuku / Root: parses official Android hardware-calibrated `dumpsys batterystats --charged`.
 * - Without Shizuku: uses standard UsageStatsManager (24h foreground usage weighted by calibrated power).
 */
public final class ConsumptionAnalyzer {

    public static final class SubItem {
        public final String label;
        public final double mah;
        public final int color;

        public SubItem(String label, double mah, int color) {
            this.label = label;
            this.mah = mah;
            this.color = color;
        }
    }

    public static final class AppItem {
        public final String name;
        public final String pkgOrUid;
        public final double mah;
        public final long fgMs;
        public final int pct;

        public AppItem(String name, String pkgOrUid, double mah, long fgMs, int pct) {
            this.name = name;
            this.pkgOrUid = pkgOrUid;
            this.mah = mah;
            this.fgMs = fgMs;
            this.pct = pct;
        }
    }

    public static final class Report {
        public boolean fromBatteryStats;
        public String sourceLabel = "";
        public boolean needsUsagePermission;
        public double totalDrainMah;
        public final List<SubItem> subsystems = new ArrayList<>();
        public final List<AppItem> apps = new ArrayList<>();
        // Per-component top apps matching Tab 1's 8 live components:
        // 0=Screen, 1=CPU, 2=Modem, 3=Wi-Fi, 4=Bluetooth, 5=NFC, 6=GPS/Sensors, 7=GPU/SoC/Other
        @SuppressWarnings("unchecked")
        public final List<AppItem>[] appsByComponent = new List[8];
        {
            for (int i = 0; i < 8; i++) appsByComponent[i] = new ArrayList<>();
        }
    }

    private final Context appCtx;
    private Report cachedReport;
    private long lastFetchMs = 0L;

    public ConsumptionAnalyzer(Context ctx) {
        this.appCtx = ctx.getApplicationContext();
    }

    public static boolean hasUsageStatsPermission(Context ctx) {
        try {
            AppOpsManager aom = (AppOpsManager) ctx.getSystemService(Context.APP_OPS_SERVICE);
            if (aom == null) return false;
            int mode = aom.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS,
                    Process.myUid(), ctx.getPackageName());
            return mode == AppOpsManager.MODE_ALLOWED;
        } catch (Throwable t) {
            return false;
        }
    }

    public synchronized Report fetch(boolean force) {
        long now = System.currentTimeMillis();
        if (!force && cachedReport != null && (now - lastFetchMs) < 30_000L) {
            return cachedReport;
        }
        Report r = null;
        if (PowerCollector.isRootGranted() && !(AdbBridge.isReady() && AdbBridge.getUid() == 0)) {
            r = fetchViaRoot();
        }
        if ((r == null || (r.subsystems.isEmpty() && r.apps.isEmpty())) && AdbBridge.isReady()) {
            String raw = AdbBridge.fetchBatteryStats();
            if (raw != null && !raw.isEmpty()) {
                r = parseBatteryStatsRaw(raw, "ADB (UID " + AdbBridge.getUid() + ")");
            }
        }
        if ((r == null || (r.subsystems.isEmpty() && r.apps.isEmpty())) && ShizukuBridge.isReady()) {
            r = fetchViaBatteryStats();
        }
        if (r == null || (r.subsystems.isEmpty() && r.apps.isEmpty())) {
            r = fetchViaUsageStats();
        }
        cachedReport = r;
        lastFetchMs = now;
        return r;
    }

    private Report fetchViaRoot() {
        String suBin = PowerCollector.findSuBinary();
        if (suBin == null) return null;
        java.lang.Process p = null;
        StringBuilder sb = new StringBuilder(8192);
        try {
            p = new ProcessBuilder(suBin).start();
            java.io.OutputStream os = p.getOutputStream();
            os.write(AdbServer.bstatsCmd().getBytes(StandardCharsets.UTF_8));
            os.write("\nexit\n".getBytes(StandardCharsets.UTF_8));
            os.flush();
            try (BufferedReader br = new BufferedReader(new InputStreamReader(p.getInputStream(), StandardCharsets.UTF_8), 8192)) {
                String line;
                while ((line = br.readLine()) != null) sb.append(line).append('\n');
            }
        } catch (Throwable t) {
            return null;
        } finally {
            if (p != null) { try { p.destroy(); } catch (Throwable ignored) {} }
        }
        if (sb.length() == 0) return null;
        return parseBatteryStatsRaw(sb.toString(), "ROOT (UID 0)");
    }

    private Report fetchViaBatteryStats() {
        ShizukuBridge.RemoteProc rp = ShizukuBridge.newProcess(new String[]{"sh", "-c", AdbServer.bstatsCmd()});
        if (rp == null) return null;
        StringBuilder sb = new StringBuilder(8192);
        try (BufferedReader br = new BufferedReader(new InputStreamReader(rp.stdout, StandardCharsets.UTF_8), 8192)) {
            String line;
            while ((line = br.readLine()) != null) sb.append(line).append('\n');
        } catch (Throwable t) {
            return null;
        } finally {
            rp.destroy();
        }
        return parseBatteryStatsRaw(sb.toString(), "Shizuku");
    }

    private Report parseBatteryStatsRaw(String raw, String srcLabel) {
        Report r = new Report();
        r.fromBatteryStats = true;
        r.sourceLabel = srcLabel;
        Map<String, Double> subMap = new HashMap<>();
        Map<String, Double> uidMap = new HashMap<>();
        @SuppressWarnings("unchecked")
        Map<String, Double>[] compUidMaps = new Map[8];
        for (int i = 0; i < 8; i++) compUidMaps[i] = new HashMap<>();
        Map<Integer, String> uidToPkg = new HashMap<>();

        boolean inBstats = false;
        boolean inGlobal = false;
        String currentUidKey = null;
        double totalCpuSec = 0.0;
        int start = 0;
        int len = raw.length();
        while (start < len) {
            int nl = raw.indexOf('\n', start);
            String line = nl >= 0 ? raw.substring(start, nl) : raw.substring(start);
            start = nl >= 0 ? nl + 1 : len;

            if ("__BSTATS__".equals(line)) {
                inBstats = true;
                continue;
            }
            if (!inBstats) {
                if (line.startsWith("package:")) {
                    int sp = line.indexOf(" uid:");
                    if (sp > 8) {
                        String pkg = line.substring(8, sp).trim();
                        int uid = parseAndroidUid(line.substring(sp + 5).trim());
                        // NEVER map shared system UIDs (< 10000) to an arbitrary first package (e.g. uid:1000 -> com.android.keychain!)
                        if (uid >= 10000 && !uidToPkg.containsKey(uid)) uidToPkg.put(uid, pkg);
                    }
                }
                continue;
            }
            String tr = line.trim();
            if (tr.startsWith("@CPU_TIME_SEC:")) {
                totalCpuSec = parseDouble(tr.substring(14), 0.0);
                continue;
            }
            if (tr.startsWith("Capacity:")) {
                int idx = tr.indexOf("Computed drain:");
                if (idx > 0) {
                    String rest = tr.substring(idx + 15).trim();
                    int comma = rest.indexOf(',');
                    r.totalDrainMah = parseDouble(comma > 0 ? rest.substring(0, comma) : rest, 0);
                }
                continue;
            }
            if ("Global".equals(tr)) {
                inGlobal = true;
                currentUidKey = null;
                continue;
            }
            if (tr.startsWith("(on battery") || tr.startsWith("(not on battery")) {
                inGlobal = false;
                continue;
            }
            if (tr.isEmpty()) {
                inGlobal = false;
                currentUidKey = null;
                continue;
            }
            if (tr.startsWith("UID ") || tr.startsWith("Uid ")) {
                inGlobal = false;
                int colon = tr.indexOf(':');
                if (colon > 4) {
                    String uidKey = tr.substring(4, colon).trim();
                    currentUidKey = uidKey;
                    String rest = tr.substring(colon + 1).trim();
                    String firstTok = rest.split("\\s+")[0];
                    double mah = parseDouble(firstTok, 0);
                    if (mah >= 0.001) uidMap.put(uidKey, mah);
                    // Legacy Android 8-13 format: "UID u0a250: 12.4 ( cpu=8.1 wifi=2.3 radio=2.0 )"
                    int lp = rest.indexOf('(');
                    int rp = rest.lastIndexOf(')');
                    if (lp >= 0 && rp > lp) {
                        parseUidComponentTokens(rest.substring(lp + 1, rp), uidKey, compUidMaps);
                    }
                }
            } else if (currentUidKey != null && line.startsWith("      ") && tr.contains("=")
                    && !tr.startsWith("(")) {
                // Modern Android 14-17 format: "      wifi=0.0155 wifi:bg=0.00275 GPU=0.217"
                parseUidComponentTokens(tr, currentUidKey, compUidMaps);
            } else if (inGlobal && line.startsWith("    ") && !line.startsWith("        ")) {
                int colon = tr.indexOf(':');
                if (colon > 0) {
                    String key = tr.substring(0, colon).trim();
                    String valPart = tr.substring(colon + 1).trim();
                    String num = valPart.split("\\s+")[0];
                    double v = parseDouble(num, 0);
                    if (v >= 0.05) subMap.put(key, v);
                }
            }
        }

        // On Android 16/17 ODPM devices (e.g. Pixel), BatteryStats Global omits "cpu:" even though
        // per-UID "Total cpu time" is recorded. Compute cumulative CPU mAh from total core-time (~55 mA/core-hr).
        boolean hasCpu = false;
        for (String k : subMap.keySet()) {
            if ("cpu".equalsIgnoreCase(k)) { hasCpu = true; break; }
        }
        if (!hasCpu && totalCpuSec >= 10.0) {
            double estCpuMah = (totalCpuSec / 3600.0) * 55.0;
            if (estCpuMah >= 0.5) {
                subMap.put("cpu", estCpuMah);
            }
        }

        double sumSub = 0;
        for (Map.Entry<String, Double> e : subMap.entrySet()) {
            sumSub += e.getValue();
            r.subsystems.add(new SubItem(labelSubsystem(e.getKey()), e.getValue(), colorSubsystem(e.getKey())));
        }
        Collections.sort(r.subsystems, (a, b) -> Double.compare(b.mah, a.mah));
        if (r.totalDrainMah <= 0) r.totalDrainMah = sumSub;

        List<Map.Entry<String, Double>> uidList = new ArrayList<>(uidMap.entrySet());
        Collections.sort(uidList, (a, b) -> Double.compare(b.getValue(), a.getValue()));
        double totalUid = 0;
        for (Map.Entry<String, Double> e : uidList) totalUid += e.getValue();
        double denom = Math.max(1.0, Math.max(r.totalDrainMah, totalUid));

        PackageManager pm = appCtx.getPackageManager();
        List<AppItem> allApps = new ArrayList<>(uidMap.size());
        for (Map.Entry<String, Double> e : uidMap.entrySet()) {
            double mah = e.getValue();
            if (mah <= 0.0001) continue;
            String uidStr = e.getKey();
            int uidNum = parseAndroidUid(uidStr);
            String pkg = uidToPkg.get(uidNum);
            String appName = pkg != null ? resolvePackageName(pm, pkg) : resolveUidName(pm, uidStr);
            allApps.add(new AppItem(appName, pkg != null ? pkg : ("UID " + uidStr), mah, 0L, 0));
        }
        r.apps.addAll(normalizeAndCap(allApps, 8));

        // Build per-component top-5 app lists (exact 100% sum via Largest Remainder + "Other" bucket!)
        for (int c = 0; c < 8; c++) {
            List<AppItem> rawComp = new ArrayList<>(compUidMaps[c].size());
            for (Map.Entry<String, Double> e : compUidMaps[c].entrySet()) {
                double mah = e.getValue();
                if (mah <= 0.00001) continue;
                String uidStr = e.getKey();
                int uidNum = parseAndroidUid(uidStr);
                String pkg = uidToPkg.get(uidNum);
                String appName = pkg != null ? resolvePackageName(pm, pkg) : resolveUidName(pm, uidStr);
                rawComp.add(new AppItem(appName, pkg != null ? pkg : ("UID " + uidStr), mah, 0L, 0));
            }
            r.appsByComponent[c].addAll(normalizeAndCap(rawComp, 5));
        }
        // If Android 16/17 ODPM omits per-UID cpu=, fall back to normalized top-5 active apps for CPU (component 1)
        if (r.appsByComponent[1].isEmpty() && !allApps.isEmpty()) {
            r.appsByComponent[1].addAll(normalizeAndCap(allApps, 5));
        }
        return r;
    }

    /**
     * Sorts apps by descending mAh, folds any tail beyond maxRows into an "Other (N)" row so no share
     * is silently dropped, and computes integer percentages via the Largest Remainder (Hamilton) method
     * so displayed percentages ALWAYS sum to 100% exactly!
     */
    private static List<AppItem> normalizeAndCap(List<AppItem> raw, int maxRows) {
        List<AppItem> out = new ArrayList<>();
        if (raw == null || raw.isEmpty() || maxRows <= 0) return out;
        List<AppItem> sorted = new ArrayList<>(raw);
        Collections.sort(sorted, (a, b) -> Double.compare(b.mah, a.mah));

        double total = 0.0;
        for (AppItem a : sorted) total += a.mah;
        if (total <= 0.0) return out;

        List<AppItem> kept = new ArrayList<>(Math.min(maxRows, sorted.size()));
        if (sorted.size() <= maxRows) {
            kept.addAll(sorted);
        } else {
            int keepN = Math.max(1, maxRows - 1);
            for (int i = 0; i < keepN; i++) kept.add(sorted.get(i));
            double restMah = 0.0;
            long restFg = 0L;
            int restCount = sorted.size() - keepN;
            for (int i = keepN; i < sorted.size(); i++) {
                restMah += sorted.get(i).mah;
                restFg += sorted.get(i).fgMs;
            }
            if (restMah > 0.0) {
                String lbl = I18n.t("Autres (", "Other (") + restCount + ")";
                kept.add(new AppItem(lbl, "other", restMah, restFg, 0));
            }
        }

        int n = kept.size();
        int[] pcts = new int[n];
        double[] rems = new double[n];
        int sumFloor = 0;
        for (int i = 0; i < n; i++) {
            double exact = (kept.get(i).mah * 100.0) / total;
            int fl = (int) Math.floor(exact);
            pcts[i] = fl;
            rems[i] = exact - fl;
            sumFloor += fl;
        }
        int remToDist = 100 - sumFloor;
        boolean[] used = new boolean[n];
        for (int k = 0; k < remToDist && k < n; k++) {
            int best = -1;
            double bestR = -1.0;
            for (int i = 0; i < n; i++) {
                if (!used[i] && rems[i] > bestR) {
                    bestR = rems[i];
                    best = i;
                }
            }
            if (best >= 0) {
                pcts[best]++;
                used[best] = true;
            }
        }
        for (int i = 0; i < n; i++) {
            AppItem a = kept.get(i);
            out.add(new AppItem(a.name, a.pkgOrUid, a.mah, a.fgMs, pcts[i]));
        }
        return out;
    }

    private static void parseUidComponentTokens(String line, String uidKey, Map<String, Double>[] compUidMaps) {
        String[] toks = line.trim().split("\\s+");
        for (String tok : toks) {
            int eq = tok.indexOf('=');
            if (eq <= 0) continue;
            String k = tok.substring(0, eq).trim().toLowerCase(Locale.US);
            // Ignore scoped sub-breakdowns like wifi:bg=, wifi:cached=, gpu:fg= to avoid double-counting!
            if (k.contains(":")) continue;
            double v = parseDouble(tok.substring(eq + 1).trim(), 0.0);
            if (v <= 0.00001) continue;
            int idx = mapKeyToComponentIndex(k);
            if (idx >= 0) {
                Double prev = compUidMaps[idx].get(uidKey);
                compUidMaps[idx].put(uidKey, (prev != null ? prev : 0.0) + v);
            }
        }
    }

    private static int mapKeyToComponentIndex(String k) {
        if ("screen".equals(k)) return 0;
        if ("cpu".equals(k) || "wake".equals(k) || "wakelock".equals(k) || "system_services".equals(k)) return 1;
        if (k.contains("radio") || "cell".equals(k) || "phone".equals(k)) return 2;
        if (k.contains("wifi")) return 3;
        if ("bt".equals(k) || k.contains("bluetooth")) return 4;
        if ("nfc".equals(k)) return 5;
        if (k.contains("gnss") || k.contains("gps") || k.contains("sensor")) return 6;
        if ("gpu".equals(k) || "tpu".equals(k) || "audio".equals(k) || "video".equals(k)
                || "camera".equals(k) || "flashlight".equals(k) || "memory".equals(k)) return 7;
        return -1;
    }

    private Report fetchViaUsageStats() {
        Report r = new Report();
        r.fromBatteryStats = false;
        if (!hasUsageStatsPermission(appCtx)) {
            r.needsUsagePermission = true;
            return r;
        }

        try {
            UsageStatsManager usm = (UsageStatsManager) appCtx.getSystemService(Context.USAGE_STATS_SERVICE);
            if (usm == null) return r;
            long end = System.currentTimeMillis();
            long start = end - 24L * 3600L * 1000L;
            List<UsageStats> list = usm.queryUsageStats(UsageStatsManager.INTERVAL_DAILY, start, end);
            if (list == null || list.isEmpty()) return r;

            Map<String, Long> fgByPkg = new HashMap<>();
            long totalFg = 0;
            for (UsageStats u : list) {
                long fg = u.getTotalTimeInForeground();
                if (fg > 5_000L) {
                    long prev = fgByPkg.containsKey(u.getPackageName()) ? fgByPkg.get(u.getPackageName()) : 0L;
                    fgByPkg.put(u.getPackageName(), prev + fg);
                    totalFg += fg;
                }
            }
            if (totalFg <= 0) return r;

            List<Map.Entry<String, Long>> sorted = new ArrayList<>(fgByPkg.entrySet());
            Collections.sort(sorted, (a, b) -> Long.compare(b.getValue(), a.getValue()));

            // Estimate mAh per app using calibrated average active system power (~base + 60% screen)
            double avgActiveMw = RebornePrefs.getCalibBaseMw(appCtx) + RebornePrefs.getCalibScreenMw(appCtx) * 0.55;
            double avgActiveMa = avgActiveMw / 3.9;

            PackageManager pm = appCtx.getPackageManager();
            List<AppItem> rawUsage = new ArrayList<>(sorted.size());
            for (Map.Entry<String, Long> e : sorted) {
                String pkg = e.getKey();
                long fgMs = e.getValue();
                double hours = fgMs / 3_600_000.0;
                double estMah = hours * avgActiveMa;
                if (estMah <= 0.001) continue;
                String label = resolvePackageName(pm, pkg);
                rawUsage.add(new AppItem(label, pkg, estMah, fgMs, 0));
                r.totalDrainMah += estMah;
            }
            r.apps.addAll(normalizeAndCap(rawUsage, 8));
            List<AppItem> top5 = normalizeAndCap(rawUsage, 5);
            r.appsByComponent[0].addAll(top5); // Screen (foreground time)
            r.appsByComponent[1].addAll(top5); // CPU (active foreground)
        } catch (Throwable ignored) {}
        return r;
    }

    private static String resolveUidName(PackageManager pm, String uidStr) {
        int uid = parseAndroidUid(uidStr);
        if (uid == 0) return I18n.t("Système / Kernel (root)", "System / Kernel (root)");
        if (uid == 1000) return I18n.t("Système Android", "Android System");
        if (uid == 1001) return I18n.t("Radio / Téléphonie", "Radio / Telephony");
        if (uid == 1010) return I18n.t("Wi-Fi Système", "Wi-Fi System");
        if (uid == 1002) return I18n.t("Bluetooth Système", "Bluetooth System");
        if (uid == 1027) return I18n.t("Service NFC", "NFC Service");
        if (uid == 2000) return "Shell (ADB)";
        if (uid >= 10000 && pm != null) {
            try {
                String[] pkgs = pm.getPackagesForUid(uid);
                if (pkgs != null && pkgs.length > 0) {
                    return resolvePackageName(pm, pkgs[0]);
                }
            } catch (Throwable ignored) {}
        }
        return "App " + uidStr;
    }

    private static String resolvePackageName(PackageManager pm, String pkg) {
        if (pm == null || pkg == null) return pkg == null ? I18n.t("Inconnu", "Unknown") : pkg;
        try {
            ApplicationInfo ai = pm.getApplicationInfo(pkg, 0);
            CharSequence cs = pm.getApplicationLabel(ai);
            if (cs != null && cs.length() > 0) return cs.toString();
        } catch (Throwable ignored) {}
        int dot = pkg.lastIndexOf('.');
        return dot >= 0 && dot + 1 < pkg.length() ? pkg.substring(dot + 1) : pkg;
    }

    private static int parseAndroidUid(String s) {
        try {
            if (s.startsWith("u0a")) return 10000 + Integer.parseInt(s.substring(3));
            if (s.startsWith("u0i")) return 99000 + Integer.parseInt(s.substring(3));
            return Integer.parseInt(s);
        } catch (Throwable t) {
            return -1;
        }
    }

    private static String labelSubsystem(String key) {
        String k = key.toLowerCase(Locale.US);
        if (k.equals("screen")) return I18n.t("Écran", "Screen");
        if (k.equals("mobile_radio") || k.equals("phone")) return "Modem / 4G-5G";
        if (k.equals("cpu")) return "CPU";
        if (k.equals("wifi")) return "Wi-Fi";
        if (k.equals("bluetooth")) return "Bluetooth";
        if (k.equals("gnss")) return "GPS / GNSS";
        if (k.equals("gpu")) return "GPU";
        if (k.equals("tpu")) return I18n.t("TPU / IA", "TPU / AI");
        if (k.equals("camera")) return I18n.t("Caméra", "Camera");
        if (k.equals("audio")) return "Audio";
        if (k.equals("video")) return I18n.t("Vidéo", "Video");
        if (k.equals("nfc")) return "NFC";
        if (k.equals("sensors")) return I18n.t("Capteurs", "Sensors");
        if (k.equals("wakelock")) return "Wakelocks";
        if (k.equals("idle") || k.equals("system_services")) return I18n.t("Système / Veille", "System / Idle");
        return key;
    }

    private static int colorSubsystem(String key) {
        String k = key.toLowerCase(Locale.US);
        if (k.equals("screen")) return 0xFF00E5FF;
        if (k.equals("mobile_radio") || k.equals("phone")) return 0xFFF43F5E;
        if (k.equals("cpu")) return 0xFFF59E0B;
        if (k.equals("wifi")) return 0xFF84CC16;      // Lime green (distinct from Cyan screen!)
        if (k.equals("bluetooth")) return 0xFF3B82F6; // Royal blue
        if (k.equals("gnss")) return 0xFF10B981;
        if (k.equals("gpu") || k.equals("tpu")) return 0xFFA855F7;
        if (k.equals("nfc")) return 0xFFEC4899;
        return 0xFF94A3B8;
    }

    private static double parseDouble(String s, double def) {
        if (s == null) return def;
        try { return Double.parseDouble(s.trim()); } catch (Throwable t) { return def; }
    }
}
