package com.reborne.power;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.widget.RemoteViews;

/**
 * Updates both Reborne Home Screen Widgets (Mini 2x1 and Full 4x1) using live or cached telemetry.
 */
public final class WidgetUpdater {
    public static final String ACTION_WIDGET_REFRESH = "com.reborne.power.ACTION_WIDGET_REFRESH";

    private WidgetUpdater() {}

    public static void updateAll(Context ctx, TelemetrySnapshot snap) {
        I18n.sync(ctx);
        if (snap == null) {
            snap = RebornePrefs.loadCachedSnapshotIfFresh(ctx, 15_000L);
            if (snap == null) {
                PowerCollector pc = new PowerCollector(ctx);
                try {
                    snap = pc.sample();
                    HistoryStore.get(ctx).flushNow();
                    RebornePrefs.cacheSnapshot(ctx, snap);
                } finally {
                    pc.close();
                }
            }
        }
        HistoryJobService.ensureScheduled(ctx);
        AppWidgetManager awm = AppWidgetManager.getInstance(ctx);
        if (awm == null) return;

        int[] miniIds = awm.getAppWidgetIds(new ComponentName(ctx, WidgetMiniProvider.class));
        if (miniIds != null && miniIds.length > 0) {
            RemoteViews rv = buildMini(ctx, snap);
            for (int id : miniIds) awm.updateAppWidget(id, rv);
        }
        int[] fullIds = awm.getAppWidgetIds(new ComponentName(ctx, WidgetFullProvider.class));
        if (fullIds != null && fullIds.length > 0) {
            RemoteViews rv = buildFull(ctx, snap);
            for (int id : fullIds) awm.updateAppWidget(id, rv);
        }
    }

    private static RemoteViews buildMini(Context ctx, TelemetrySnapshot s) {
        RemoteViews rv = new RemoteViews(ctx.getPackageName(), R.layout.widget_mini);
        rv.setInt(R.id.w_mini_root, "setBackgroundResource",
                RebornePrefs.isAmoled(ctx) ? R.drawable.widget_bg_amoled : R.drawable.widget_bg);
        rv.setTextViewText(R.id.w_mini_soc, s.socPercent + "%");

        if (s.plugged) {
            String main = (s.pInMw > 0 || s.hasLiveInputCurrent) ? ("⚡ " + Fmt.w2(s.pInMw)) : ("⚡ " + Fmt.sw2(s.pBatMw));
            rv.setTextViewText(R.id.w_mini_main, main);
            rv.setTextColor(R.id.w_mini_main, 0xFF00E5FF);
            if (s.isThrottled && s.throttlePercent > 0) {
                rv.setTextViewText(R.id.w_mini_sub, "⚠ -" + s.throttlePercent + "% • Sys " + Fmt.w1(s.pSysMw));
                rv.setTextColor(R.id.w_mini_sub, 0xFFF59E0B);
            } else {
                long eff = s.effPmicPermille >= 0 ? s.effPmicPermille : s.effGlobalPermille;
                boolean est = s.effPmicPermille >= 0 ? s.isEffPmicEstimated() : s.pInEstimated;
                String es = eff >= 0 ? (" • η" + (est ? "~" : "") + ((eff + 5L) / 10L) + "%") : "";
                rv.setTextViewText(R.id.w_mini_sub, "Bat " + Fmt.sw1(s.pBatMw) + " • Sys " + Fmt.w1(s.pSysMw) + es);
                rv.setTextColor(R.id.w_mini_sub, 0xFF94A3B8);
            }
        } else if (s.rtxActive) {
            String main = s.rtxTransferring && s.pRtxMw > 0
                    ? ("⚡ TX " + (s.rtxMeasured ? "" : "~") + Fmt.w2(s.pRtxMw))
                    : ("⚡ " + I18n.t("Qi TX prêt", "Qi TX ready"));
            rv.setTextViewText(R.id.w_mini_main, main);
            rv.setTextColor(R.id.w_mini_main, 0xFFA78BFA);
            rv.setTextViewText(R.id.w_mini_sub, "Bat -" + Fmt.w1(s.pBatOutMw) + " • Sys " + Fmt.w1(s.pSysMw));
            rv.setTextColor(R.id.w_mini_sub, 0xFF94A3B8);
        } else {
            rv.setTextViewText(R.id.w_mini_main, "🔋 " + Fmt.w2(s.pSysMw));
            rv.setTextColor(R.id.w_mini_main, 0xFFF43F5E);
            rv.setTextViewText(R.id.w_mini_sub, Fmt.v2(s.vBatUv) + " • " + (Math.abs(s.iBatUa) / 1000L) + "mA • " + Fmt.d1(s.tempDeciC) + "°C");
            rv.setTextColor(R.id.w_mini_sub, 0xFF94A3B8);
        }
        rv.setOnClickPendingIntent(R.id.w_mini_root, openPi(ctx));
        rv.setOnClickPendingIntent(R.id.w_mini_refresh, refPi(ctx, WidgetMiniProvider.class, 11));
        return rv;
    }

    private static RemoteViews buildFull(Context ctx, TelemetrySnapshot s) {
        RemoteViews rv = new RemoteViews(ctx.getPackageName(), R.layout.widget_full);
        rv.setInt(R.id.w_full_root, "setBackgroundResource",
                RebornePrefs.isAmoled(ctx) ? R.drawable.widget_bg_amoled : R.drawable.widget_bg);

        if (s.isThrottled && s.throttlePercent > 0) {
            rv.setTextViewText(R.id.w_full_proto, I18n.t("⚠ Bridé -", "⚠ Throttled -") + s.throttlePercent + "% • " + s.activeProtocol);
            rv.setTextColor(R.id.w_full_proto, 0xFFF59E0B);
        } else {
            rv.setTextViewText(R.id.w_full_proto, s.activeProtocol);
            rv.setTextColor(R.id.w_full_proto, 0xFF94A3B8);
        }
        rv.setTextViewText(R.id.w_full_soc, s.socPercent + "% • " + Fmt.d1(s.tempDeciC) + "°C");

        if (s.plugged) {
            rv.setTextViewText(R.id.w_full_in_w, (s.pInMw > 0 || s.hasLiveInputCurrent) ? ((s.pInEstimated ? "~" : "") + Fmt.w(s.pInMw)) : "—W");
            rv.setTextViewText(R.id.w_full_in_sub, Fmt.v2(s.vInUv) + "•" + ((s.iInUa > 0 || s.hasLiveInputCurrent) ? Fmt.a2(s.iInUa) : "—"));
        } else if (s.rtxActive) {
            rv.setTextViewText(R.id.w_full_in_w, s.rtxTransferring && s.pRtxMw > 0
                    ? ((s.rtxMeasured ? "" : "~") + Fmt.w(s.pRtxMw))
                    : I18n.t("PRÊT", "READY"));
            rv.setTextViewText(R.id.w_full_in_sub, I18n.t("Qi TX (Inversé)", "Qi TX (Reverse)"));
        } else {
            rv.setTextViewText(R.id.w_full_in_w, "0.0W");
            rv.setTextViewText(R.id.w_full_in_sub, I18n.t("Débranché", "Unplugged"));
        }

        rv.setTextViewText(R.id.w_full_bat_w, (s.pBatMw >= 0 ? "+" : "-") + Fmt.w(Math.abs(s.pBatMw)));
        rv.setTextColor(R.id.w_full_bat_w, s.pBatMw >= 0 ? 0xFF10B981 : 0xFFF43F5E);
        rv.setTextViewText(R.id.w_full_bat_sub, Fmt.v2(s.vBatUv) + "•" + (s.iBatUa >= 0 ? "+" : "") + (s.iBatUa / 1000L) + "mA");

        boolean hasSys = !s.plugged || s.hasBuckOutput || s.pInMw > 0 || s.hasLiveInputCurrent || s.pSysMw > 0;
        rv.setTextViewText(R.id.w_full_sys_w, hasSys ? ((s.pSysEstimated ? "~" : "") + Fmt.w(s.pSysMw)) : "—W");

        long eff = s.effPmicPermille >= 0 ? s.effPmicPermille : s.effGlobalPermille;
        boolean est = s.effPmicPermille >= 0 ? s.isEffPmicEstimated() : s.pInEstimated;
        rv.setTextViewText(R.id.w_full_eff_sub, (s.plugged && eff >= 0) ? ("η " + (est ? "~" : "") + Fmt.d1(eff) + "%")
                : (s.rBatMohm > 0 ? ("Ri " + s.rBatMohm + "mΩ") : (s.plugged ? "η —" : I18n.t("Sur bat.", "On bat."))));

        rv.setOnClickPendingIntent(R.id.w_full_root, openPi(ctx));
        rv.setOnClickPendingIntent(R.id.w_full_refresh, refPi(ctx, WidgetFullProvider.class, 12));
        return rv;
    }

    private static PendingIntent openPi(Context ctx) {
        Intent i = new Intent(ctx, MainActivity.class);
        i.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        return PendingIntent.getActivity(ctx, 10, i, PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 23 ? PendingIntent.FLAG_IMMUTABLE : 0));
    }

    private static PendingIntent refPi(Context ctx, Class<?> cls, int req) {
        Intent i = new Intent(ctx, cls).setAction(ACTION_WIDGET_REFRESH);
        return PendingIntent.getBroadcast(ctx, req, i, PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 23 ? PendingIntent.FLAG_IMMUTABLE : 0));
    }
}
