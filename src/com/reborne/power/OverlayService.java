package com.reborne.power;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.graphics.PixelFormat;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.Looper;
import android.provider.Settings;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * Ultra-lightweight draggable floating HUD overlay showing live Reborne power telemetry.
 */
public final class OverlayService extends Service {
    public static final String ACTION_STOP = "com.reborne.power.ACTION_STOP_OVERLAY";
    public static final String ACTION_REFRESH_THEME = "com.reborne.power.ACTION_REFRESH_OVERLAY_THEME";
    private static final String CHANNEL_ID = "reborne_overlay";
    private static final int NOTIF_ID = 7002;
    private static volatile boolean running = false;

    private WindowManager wm;
    private WindowManager.LayoutParams lp;
    private LinearLayout rootView;
    private TextView tvLine1, tvLine2, tvWarn;
    private float dp;

    private Handler mainH, workerH;
    private HandlerThread worker;
    private PowerCollector collector;
    private long lastWidgetMs = 0L;

    public static boolean isRunning() { return running; }

    @Override
    public void onCreate() {
        super.onCreate();
        I18n.sync(this);
        dp = getResources().getDisplayMetrics().density;
        mainH = new Handler(Looper.getMainLooper());
        wm = (WindowManager) getSystemService(WINDOW_SERVICE);
        NotificationManager nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
        if (Build.VERSION.SDK_INT >= 26 && nm != null) {
            NotificationChannel ch = new NotificationChannel(CHANNEL_ID, I18n.t("Overlay Reborne", "Reborne Overlay"), NotificationManager.IMPORTANCE_MIN);
            ch.setShowBadge(false); ch.setSound(null, null);
            nm.createNotificationChannel(ch);
        }
        collector = new PowerCollector(this);
        worker = new HandlerThread("reborne-overlay", android.os.Process.THREAD_PRIORITY_BACKGROUND);
        worker.start();
        workerH = new Handler(worker.getLooper());
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        String act = intent != null ? intent.getAction() : null;
        if (ACTION_STOP.equals(act)) { RebornePrefs.setOverlayEnabled(this, false); stopSelf(); return START_NOT_STICKY; }
        if (ACTION_REFRESH_THEME.equals(act)) { I18n.sync(this); if (rootView != null) applyTheme(); return START_STICKY; }
        if (Build.VERSION.SDK_INT >= 23 && !Settings.canDrawOverlays(this)) {
            RebornePrefs.setOverlayEnabled(this, false); stopSelf(); return START_NOT_STICKY;
        }
        running = true;
        RebornePrefs.setOverlayEnabled(this, true);
        startForeground(NOTIF_ID, buildNotif());
        if (rootView == null) createView();
        workerH.removeCallbacks(pollTask);
        workerH.post(pollTask);
        return START_STICKY;
    }

    private void createView() {
        rootView = new LinearLayout(this);
        rootView.setOrientation(LinearLayout.VERTICAL);
        rootView.setPadding(dp(10), dp(7), dp(10), dp(7));

        LinearLayout top = new LinearLayout(this);
        top.setOrientation(LinearLayout.HORIZONTAL);
        top.setGravity(Gravity.CENTER_VERTICAL);

        tvLine1 = mkTv(I18n.t("REBORNE • Démarrage…", "REBORNE • Starting…"), 0xFFF1F5F9, 11f, true);
        TextView btnX = mkTv(" ✕", 0xFF94A3B8, 12f, false);
        btnX.setPadding(dp(6), 0, 0, 0);
        btnX.setOnClickListener(new View.OnClickListener() {
            @Override public void onClick(View v) { RebornePrefs.setOverlayEnabled(OverlayService.this, false); stopSelf(); }
        });
        top.addView(tvLine1);
        top.addView(btnX);

        tvLine2 = mkTv("—", 0xFF94A3B8, 10f, false);
        tvWarn = mkTv("", 0xFFF59E0B, 9.5f, true);
        tvWarn.setVisibility(View.GONE);

        rootView.addView(top);
        rootView.addView(tvLine2);
        rootView.addView(tvWarn);
        applyTheme();

        lp = new WindowManager.LayoutParams(-2, -2,
                Build.VERSION.SDK_INT >= 26 ? WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY : WindowManager.LayoutParams.TYPE_PHONE,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                PixelFormat.TRANSLUCENT);
        lp.gravity = Gravity.TOP | Gravity.START;
        lp.x = RebornePrefs.getOverlayX(this, dp(16));
        lp.y = RebornePrefs.getOverlayY(this, dp(90));

        rootView.setOnTouchListener(new View.OnTouchListener() {
            private int sx, sy; private float tx, ty; private boolean moved;
            @Override public boolean onTouch(View v, MotionEvent e) {
                int a = e.getAction();
                if (a == MotionEvent.ACTION_DOWN) { sx = lp.x; sy = lp.y; tx = e.getRawX(); ty = e.getRawY(); moved = false; return true; }
                if (a == MotionEvent.ACTION_MOVE) {
                    int dx = (int) (e.getRawX() - tx), dy = (int) (e.getRawY() - ty);
                    if (Math.abs(dx) > dp(4) || Math.abs(dy) > dp(4)) moved = true;
                    lp.x = sx + dx; lp.y = sy + dy;
                    try { wm.updateViewLayout(rootView, lp); } catch (Throwable ignored) {}
                    return true;
                }
                if (a == MotionEvent.ACTION_UP) {
                    if (moved) RebornePrefs.saveOverlayPos(OverlayService.this, lp.x, lp.y);
                    else startActivity(new Intent(OverlayService.this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP));
                    return true;
                }
                return false;
            }
        });
        try { wm.addView(rootView, lp); } catch (Throwable t) { stopSelf(); }
    }

    private TextView mkTv(String s, int col, float sp, boolean bold) {
        TextView t = new TextView(this);
        t.setText(s); t.setTextColor(col); t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTypeface(bold ? Typeface.create(Typeface.MONOSPACE, Typeface.BOLD) : Typeface.MONOSPACE);
        return t;
    }

    private void applyTheme() {
        if (rootView == null) return;
        int ap = RebornePrefs.getOverlayAlpha(this);
        int bgA = Math.round((ap / 100f) * 245f);
        int brA = Math.min(255, Math.round((ap / 100f) * 160f) + 35);
        GradientDrawable bg = new GradientDrawable();
        bg.setColor((bgA << 24) | (RebornePrefs.isAmoled(this) ? 0x000000 : 0x0C1322));
        bg.setCornerRadius(dp(14));
        bg.setStroke(Math.max(1, dp(1)), (brA << 24) | 0x00E5FF);
        rootView.setBackground(bg);
        rootView.setAlpha(Math.max(0.55f, Math.min(1f, 0.45f + (ap / 100f) * 0.55f)));
    }

    private final Runnable pollTask = new Runnable() {
        @Override public void run() {
            if (!running) return;
            final TelemetrySnapshot s = collector.sample();
            long now = System.currentTimeMillis();
            if (now - lastWidgetMs >= 5000L) {
                lastWidgetMs = now;
                RebornePrefs.cacheSnapshot(OverlayService.this, s);
                WidgetUpdater.updateAll(OverlayService.this, s);
            }
            mainH.post(new Runnable() { @Override public void run() { updateUi(s); } });
            if (running) workerH.postDelayed(this, RebornePrefs.getPollIntervalMs(OverlayService.this));
        }
    };

    private void updateUi(TelemetrySnapshot s) {
        if (rootView == null || s == null) return;
        if (s.plugged) {
            String inS = (s.pInMw > 0 || s.hasLiveInputCurrent) ? ("⚡ " + Fmt.w1(s.pInMw) + " (" + Fmt.v2(s.vInUv) + ")") : ("⚡ " + Fmt.v2(s.vInUv));
            boolean hasSys = s.hasBuckOutput || s.pInMw > 0 || s.hasLiveInputCurrent || s.pSysMw > 0;
            tvLine1.setText(inS + " • Bat " + Fmt.sw1(s.pBatMw) + " • Sys " + (hasSys ? Fmt.w1(s.pSysMw) : "—"));
            long eff = s.effPmicPermille >= 0 ? s.effPmicPermille : s.effGlobalPermille;
            boolean est = s.effPmicPermille >= 0 ? s.isEffPmicEstimated() : s.pInEstimated;
            String es = eff >= 0 ? ("η " + (est ? "~" : "") + ((eff + 5L) / 10L) + "% • ") : "";
            tvLine2.setText(es + s.socPercent + "% • " + Fmt.d1(s.tempDeciC) + "°C" + (s.rInMohm > 0 ? (" • Ri " + s.rInMohm + "mΩ") : ""));
        } else {
            tvLine1.setText("🔋 Sys " + Fmt.w2(s.pSysMw) + " • " + Fmt.v2(s.vBatUv) + " • " + (Math.abs(s.iBatUa) / 1000L) + "mA");
            tvLine2.setText(s.socPercent + "% • " + Fmt.d1(s.tempDeciC) + "°C" + (s.rBatMohm > 0 ? (" • Ri " + s.rBatMohm + "mΩ") : ""));
        }
        if (s.isThrottled && s.throttlePercent > 0) {
            tvWarn.setVisibility(View.VISIBLE);
            tvWarn.setText(I18n.t("⚠ Bridé -", "⚠ Throttled -") + s.throttlePercent + "% • " + s.throttleReason);
        } else {
            tvWarn.setVisibility(View.GONE);
        }
    }

    private Notification buildNotif() {
        int pf = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 23 ? PendingIntent.FLAG_IMMUTABLE : 0);
        PendingIntent sPi = PendingIntent.getService(this, 2, new Intent(this, OverlayService.class).setAction(ACTION_STOP), pf);
        Notification.Builder b = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(this, CHANNEL_ID) : new Notification.Builder(this);
        return b.setSmallIcon(android.R.drawable.ic_lock_idle_charging).setContentTitle(I18n.t("Overlay Reborne actif", "Reborne Overlay active"))
                .setContentText(I18n.t("Glissez la fenêtre flottante pour la déplacer", "Drag floating pill to move")).setOngoing(true)
                .addAction(new Notification.Action.Builder(0, I18n.t("Fermer", "Close"), sPi).build()).build();
    }

    @Override
    public void onDestroy() {
        running = false;
        if (workerH != null) workerH.removeCallbacksAndMessages(null);
        if (worker != null) worker.quitSafely();
        if (collector != null) collector.close();
        if (rootView != null && wm != null) { try { wm.removeView(rootView); } catch (Throwable ignored) {} rootView = null; }
        super.onDestroy();
    }

    @Override public IBinder onBind(Intent intent) { return null; }
    private int dp(int v) { return Math.round(v * dp); }
}
