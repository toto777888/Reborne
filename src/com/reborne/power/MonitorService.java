package com.reborne.power;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;

/**
 * Optional ultra-lightweight Foreground Service showing live power metrics in the notification shade.
 */
public final class MonitorService extends Service {
    public static final String ACTION_STOP = "com.reborne.power.ACTION_STOP_NOTIF";
    private static final String CHANNEL_ID = "reborne_live";
    private static final int NOTIF_ID = 7001;
    private static volatile boolean running = false;

    private HandlerThread worker;
    private Handler handler;
    private PowerCollector collector;
    private NotificationManager nm;
    private long lastCacheMs = 0L;
    private long lastPassiveMs = 0L;
    private boolean rxRegistered = false;

    private final BroadcastReceiver batRx = new BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) {
            if (!running || handler == null) return;
            long now = System.currentTimeMillis();
            if (now - lastPassiveMs < 30_000L) return;
            lastPassiveMs = now;
            handler.post(new Runnable() {
                @Override public void run() {
                    if (!running || collector == null) return;
                    try {
                        collector.sample();
                        HistoryStore.get(MonitorService.this).flushNow();
                    } catch (Throwable ignored) {}
                }
            });
        }
    };

    public static boolean isRunning() { return running; }

    @Override
    public void onCreate() {
        super.onCreate();
        I18n.sync(this);
        nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
        if (Build.VERSION.SDK_INT >= 26 && nm != null) {
            NotificationChannel ch = new NotificationChannel(CHANNEL_ID, I18n.t("Télémétrie Reborne", "Reborne Telemetry"), NotificationManager.IMPORTANCE_LOW);
            ch.setShowBadge(false);
            ch.setSound(null, null);
            nm.createNotificationChannel(ch);
        }
        collector = new PowerCollector(this);
        worker = new HandlerThread("reborne-notif", android.os.Process.THREAD_PRIORITY_BACKGROUND);
        worker.start();
        handler = new Handler(worker.getLooper());
        try {
            registerReceiver(batRx, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
            rxRegistered = true;
        } catch (Throwable ignored) {}
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && ACTION_STOP.equals(intent.getAction())) { stopSelf(); return START_NOT_STICKY; }
        running = true;
        I18n.sync(this);
        startForeground(NOTIF_ID, buildNotif(I18n.t("Reborne actif", "Reborne active"), I18n.t("Collecte de la télémétrie…", "Collecting telemetry…")));
        handler.removeCallbacks(tick);
        handler.post(tick);
        return START_STICKY;
    }

    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            if (!running) return;
            TelemetrySnapshot s = collector.sample();
            long now = System.currentTimeMillis();
            if (now - lastCacheMs >= 6000L) {
                lastCacheMs = now;
                RebornePrefs.cacheSnapshot(MonitorService.this, s);
                WidgetUpdater.updateAll(MonitorService.this, s);
            }
            String title, body;
            if (s.plugged) {
                long eff = s.effPmicPermille >= 0 ? s.effPmicPermille : s.effGlobalPermille;
                boolean est = s.effPmicPermille >= 0 ? s.isEffPmicEstimated() : s.pInEstimated;
                String es = eff >= 0 ? (" • η " + (est ? "~" : "") + ((eff + 5L) / 10L) + "%") : "";
                String ws = (s.isThrottled && s.throttlePercent > 0) ? (" • ⚠-" + s.throttlePercent + "%") : "";
                title = "In " + Fmt.w2(s.pInMw) + " (" + Fmt.v2(s.vInUv) + ") • Bat " + Fmt.sw2(s.pBatMw) + es + ws;
                body = "Sys " + Fmt.w2(s.pSysMw) + " • " + s.activeProtocol + " • " + s.socPercent + "% • " + Fmt.d1(s.tempDeciC) + "°C";
            } else if (s.rtxActive) {
                String txStr = s.rtxTransferring && s.pRtxMw > 0
                        ? ((s.rtxMeasured ? "" : "~") + Fmt.w2(s.pRtxMw))
                        : I18n.t("Prêt", "Ready");
                title = "Qi TX " + txStr + " • Sys " + (s.pSysEstimated ? "~" : "") + Fmt.w2(s.pSysMw) + " • Bat -" + Fmt.w2(s.pBatOutMw);
                body = I18n.t("Partage batterie • ", "Battery Share • ") + s.socPercent + "% • " + Fmt.d1(s.tempDeciC) + "°C";
            } else {
                title = I18n.t("Conso Tel ", "Phone Draw ") + Fmt.w2(s.pSysMw) + " (" + Fmt.v2(s.vBatUv) + " • " + (Math.abs(s.iBatUa) / 1000L) + "mA)";
                body = I18n.t("Batterie ", "Battery ") + s.socPercent + "% • " + Fmt.d1(s.tempDeciC) + "°C" + (s.rBatMohm > 0 ? (" • Ri " + s.rBatMohm + "mΩ") : "");
            }
            if (nm != null) nm.notify(NOTIF_ID, buildNotif(title, body));
            handler.postDelayed(this, 2000L);
        }
    };

    private Notification buildNotif(String title, String text) {
        int pf = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 23 ? PendingIntent.FLAG_IMMUTABLE : 0);
        PendingIntent cPi = PendingIntent.getActivity(this, 0,
                new Intent(this, MainActivity.class).setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP), pf);
        PendingIntent sPi = PendingIntent.getService(this, 1,
                new Intent(this, MonitorService.class).setAction(ACTION_STOP), pf);
        Notification.Builder b = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(this, CHANNEL_ID) : new Notification.Builder(this);
        return b.setSmallIcon(android.R.drawable.ic_lock_idle_charging)
                .setContentTitle(title).setContentText(text).setOngoing(true).setOnlyAlertOnce(true)
                .setContentIntent(cPi).addAction(new Notification.Action.Builder(0, I18n.t("Arrêter", "Stop"), sPi).build()).build();
    }

    @Override
    public void onDestroy() {
        running = false;
        if (rxRegistered) {
            rxRegistered = false;
            try { unregisterReceiver(batRx); } catch (Throwable ignored) {}
        }
        HistoryStore.get(this).flushNow();
        if (handler != null) handler.removeCallbacksAndMessages(null);
        if (worker != null) worker.quitSafely();
        if (collector != null) collector.close();
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent intent) { return null; }
}
