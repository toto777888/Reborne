package com.reborne.power;

import android.content.Context;
import android.content.SharedPreferences;

/**
 * Compact SharedPreferences store for Reborne settings and single-string cached telemetry.
 */
public final class RebornePrefs {
    private static final String PREFS = "reborne_prefs";

    private RebornePrefs() {}

    private static SharedPreferences sp(Context ctx) {
        return ctx.getApplicationContext().getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    public static boolean isAmoled(Context ctx) { return sp(ctx).getBoolean("amoled_theme", false); }
    public static void setAmoled(Context ctx, boolean v) { sp(ctx).edit().putBoolean("amoled_theme", v).apply(); }

    public static boolean isOverlayEnabled(Context ctx) { return sp(ctx).getBoolean("overlay_enabled", false); }
    public static void setOverlayEnabled(Context ctx, boolean v) { sp(ctx).edit().putBoolean("overlay_enabled", v).apply(); }

    public static long getPollIntervalMs(Context ctx) {
        long v = sp(ctx).getLong("poll_interval_ms", 1000L);
        return (v < 500L || v > 5000L) ? 1000L : v;
    }
    public static void setPollIntervalMs(Context ctx, long ms) { sp(ctx).edit().putLong("poll_interval_ms", ms).apply(); }

    public static int getOverlayX(Context ctx, int def) { return sp(ctx).getInt("overlay_x", def); }
    public static int getOverlayY(Context ctx, int def) { return sp(ctx).getInt("overlay_y", def); }
    public static void saveOverlayPos(Context ctx, int x, int y) {
        sp(ctx).edit().putInt("overlay_x", x).putInt("overlay_y", y).apply();
    }

    public static int getOverlayAlpha(Context ctx) {
        int a = sp(ctx).getInt("overlay_alpha", 90);
        return Math.max(20, Math.min(100, a));
    }
    public static void setOverlayAlpha(Context ctx, int pct) {
        sp(ctx).edit().putInt("overlay_alpha", Math.max(20, Math.min(100, pct))).apply();
    }

    public static boolean isFlowDetailed(Context ctx) { return sp(ctx).getBoolean("flow_detailed", false); }
    public static void setFlowDetailed(Context ctx, boolean v) { sp(ctx).edit().putBoolean("flow_detailed", v).apply(); }

    public static boolean isFlowFullHw(Context ctx) { return sp(ctx).getBoolean("flow_full_hw", false); }
    public static void setFlowFullHw(Context ctx, boolean v) { sp(ctx).edit().putBoolean("flow_full_hw", v).apply(); }

    public static boolean isAlertNotifEnabled(Context ctx) { return sp(ctx).getBoolean("alert_notif_enabled", false); }
    public static void setAlertNotifEnabled(Context ctx, boolean v) { sp(ctx).edit().putBoolean("alert_notif_enabled", v).apply(); }

    public static int getLangMode(Context ctx) {
        int m = sp(ctx).getInt("lang_mode", I18n.LANG_AUTO);
        return (m < 0 || m > 2) ? I18n.LANG_AUTO : m;
    }
    public static void setLangMode(Context ctx, int mode) {
        sp(ctx).edit().putInt("lang_mode", Math.max(0, Math.min(2, mode))).apply();
    }

    public static float getCalibBaseMw(Context ctx) { return sp(ctx).getFloat("cal_base_mw", 550f); }
    public static float getCalibScreenMw(Context ctx) { return sp(ctx).getFloat("cal_screen_mw", 950f); }
    public static int getCalibCount(Context ctx) { return sp(ctx).getInt("cal_count", 0); }
    public static void saveCalibration(Context ctx, float baseMw, float screenMw, int count) {
        sp(ctx).edit().putFloat("cal_base_mw", baseMw).putFloat("cal_screen_mw", screenMw).putInt("cal_count", count).apply();
    }

    public static void cacheSnapshot(Context ctx, TelemetrySnapshot s) {
        if (s == null) return;
        long eff = s.effPmicPermille >= 0 ? s.effPmicPermille : s.effGlobalPermille;
        int bits = (s.plugged ? 1 : 0) | (s.hasLiveVbus ? 2 : 0) | (s.hasLiveInputCurrent ? 4 : 0)
                | (s.pSysEstimated ? 8 : 0) | (s.effPmicPermille >= 0 ? 16 : 0) | (s.isThrottled ? 32 : 0)
                | (s.pInEstimated ? 64 : 0);
        String p = (s.activeProtocol == null ? "—" : s.activeProtocol).replace('|', '/');
        String r = (s.throttleReason == null ? "" : s.throttleReason).replace('|', '/');
        String packed = System.currentTimeMillis() + "|" + bits + "|" + s.vInUv + "|" + s.iInUa + "|" + s.pInMw + "|"
                + s.vBatUv + "|" + s.iBatUa + "|" + s.pBatMw + "|" + s.pSysMw + "|" + eff + "|" + s.rBatMohm + "|"
                + s.socPercent + "|" + s.tempDeciC + "|" + s.throttlePercent + "|" + s.pluggedType + "|" + p + "|" + r;
        sp(ctx).edit().putString("snap_v2", packed).apply();
    }

    public static TelemetrySnapshot loadCachedSnapshotIfFresh(Context ctx, long maxAgeMs) {
        String raw = sp(ctx).getString("snap_v2", null);
        if (raw == null) return null;
        String[] f = raw.split("\\|", -1);
        if (f.length < 17) return null;
        try {
            long ts = Long.parseLong(f[0]);
            if (ts == 0L || (System.currentTimeMillis() - ts) > maxAgeMs) return null;
            int bits = Integer.parseInt(f[1]);
            TelemetrySnapshot s = new TelemetrySnapshot();
            s.plugged = (bits & 1) != 0;
            s.hasLiveVbus = (bits & 2) != 0;
            s.hasLiveInputCurrent = (bits & 4) != 0;
            s.pSysEstimated = (bits & 8) != 0;
            s.isThrottled = (bits & 32) != 0;
            s.pInEstimated = (bits & 64) != 0;
            s.vInUv = Long.parseLong(f[2]);
            s.iInUa = Long.parseLong(f[3]);
            s.pInMw = Long.parseLong(f[4]);
            s.vBatUv = Long.parseLong(f[5]);
            s.iBatUa = Long.parseLong(f[6]);
            s.pBatMw = Long.parseLong(f[7]);
            s.pSysMw = Long.parseLong(f[8]);
            long eff = Long.parseLong(f[9]);
            if ((bits & 16) != 0) s.effPmicPermille = eff;
            else s.effGlobalPermille = eff;
            s.rBatMohm = Long.parseLong(f[10]);
            s.socPercent = Integer.parseInt(f[11]);
            s.tempDeciC = Integer.parseInt(f[12]);
            s.throttlePercent = Integer.parseInt(f[13]);
            s.pluggedType = Integer.parseInt(f[14]);
            s.activeProtocol = f[15];
            s.throttleReason = f[16];
            return s;
        } catch (Throwable t) {
            return null;
        }
    }
}
