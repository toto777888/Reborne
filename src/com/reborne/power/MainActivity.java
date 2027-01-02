package com.reborne.power;

import android.Manifest;
import android.app.Activity;
import android.appwidget.AppWidgetManager;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.Uri;
import android.os.BatteryManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.Settings;
import android.view.Choreographer;
import android.view.MotionEvent;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.widget.Toast;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Locale;

/**
 * Reborne — Ultra-Slim SurfaceView Host for the 100% Pure-ASM Native UI Engine.
 * Zero Java View hierarchy, zero Skia, zero EGL/GL!
 * All rendering, charts, animations, scrolling, hit-testing, and settings execute in AArch64 ASM.
 */
public final class MainActivity extends Activity implements ShizukuBridge.Listener, SurfaceHolder.Callback {
    private static final long[] HIST_RANGES = {3600L, 21600L, 86400L, 604800L};

    private SurfaceView surfaceView;
    private Handler mainH, pollH, renderH;
    private HandlerThread pollThread, renderThread;
    private PowerCollector collector;
    private ConsumptionAnalyzer consoAnalyzer;

    private final long[] telBuf = new long[58];
    private final StringBuilder strBuilder = new StringBuilder(1024);

    private volatile boolean active, surfaceReady, pendingElevReset, hasFlow;
    private volatile boolean vsyncScheduled, vsyncDirty, flinging, renderBusy;
    private volatile int pollGen, activeTab, histRangeIdx, histMode, topInsetPx, botInsetPx;
    private boolean amoled, flowDetailed, flowFullHw, alertNotif, showSettings, pendingOverlay;
    private int overlayAlpha = 90, langMode = I18n.LANG_AUTO;
    private int selectedCompIdx = -1;
    private volatile ConsumptionAnalyzer.Report lastConsoReport;
    private long cachedPollMs = 1000L, lastWidgetMs, lastHistMs, lastAnimMs, lastPollRenderMs;
    private int phaseMilli = 0;
    private boolean animCharging = false;
    private float maxRefreshRate = 60f, minRefreshRate = 60f, curReqFps = -1f;
    private boolean scrollHighHz = false;
    private final Runnable dropRefreshCb = new Runnable() {
        @Override public void run() {
            if (!flinging) {
                scrollHighHz = false;
                applyTargetFrameRate();
            }
        }
    };
    private String appVersion = "1.0.0";
    private TelemetrySnapshot lastSnap;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        try {
            String vn = getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
            if (vn != null && !vn.isEmpty()) appVersion = vn;
        } catch (Throwable ignored) {}
        amoled = RebornePrefs.isAmoled(this);
        flowDetailed = RebornePrefs.isFlowDetailed(this);
        flowFullHw = RebornePrefs.isFlowFullHw(this);
        alertNotif = RebornePrefs.isAlertNotifEnabled(this);
        langMode = RebornePrefs.getLangMode(this);
        I18n.sync(this);
        overlayAlpha = RebornePrefs.getOverlayAlpha(this);
        cachedPollMs = RebornePrefs.getPollIntervalMs(this);
        mainH = new Handler(Looper.getMainLooper());
        applyBarColors();
        detectRefreshRates();

        surfaceView = new SurfaceView(this);
        surfaceView.getHolder().addCallback(this);
        surfaceView.setOnApplyWindowInsetsListener(new View.OnApplyWindowInsetsListener() {
            @Override public WindowInsets onApplyWindowInsets(View v, WindowInsets in) {
                topInsetPx = in.getSystemWindowInsetTop();
                botInsetPx = in.getSystemWindowInsetBottom();
                if (surfaceReady) {
                    final SurfaceHolder h = surfaceView.getHolder();
                    renderH.post(new Runnable() {
                        @Override public void run() {
                            NativeCore.nativeUiSetSurface(h.getSurface(), surfaceView.getWidth(), surfaceView.getHeight(), topInsetPx, botInsetPx);
                            NativeCore.nativeUiRender(phaseMilli);
                        }
                    });
                }
                return in;
            }
        });
        setContentView(surfaceView);

        renderThread = new HandlerThread("reborne-asm-ui", android.os.Process.THREAD_PRIORITY_DISPLAY);
        renderThread.start();
        renderH = new Handler(renderThread.getLooper());

        pollThread = new HandlerThread("reborne-poll", android.os.Process.THREAD_PRIORITY_DEFAULT);
        pollThread.start();
        pollH = new Handler(pollThread.getLooper());

        TelemetrySnapshot cached = RebornePrefs.loadCachedSnapshotIfFresh(this, 600_000L);
        if (cached != null) { lastSnap = cached; pushTelemetry(cached); }
        pushPrefs();

        pollH.post(new Runnable() {
            @Override public void run() {
                initCollectors();
                ShizukuBridge.tryRequestBinder(MainActivity.this);
                android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_BACKGROUND);
            }
        });

        ShizukuBridge.addListener(this);
        AdbBridge.addListener(this);
        HistoryJobService.ensureScheduled(this);
    }

    private void initCollectors() {
        if (collector == null) collector = new PowerCollector(this);
        if (consoAnalyzer == null) consoAnalyzer = new ConsumptionAnalyzer(this);
    }

    private void applyBarColors() {
        Window w = getWindow();
        int bg = amoled ? Color.BLACK : 0xFF070B13;
        w.setStatusBarColor(bg);
        w.setNavigationBarColor(bg);
        if (Build.VERSION.SDK_INT >= 30) w.setDecorFitsSystemWindows(false);
    }

    private void pushPrefs() {
        boolean elev = lastSnap != null && lastSnap.privilegeMode != TelemetrySnapshot.MODE_ANDROID_API;
        boolean shizVis = !elev && ShizukuBridge.isManagerInstalled(this);
        int flags = (amoled ? 1 : 0)
                | (flowDetailed ? 2 : 0)
                | (MonitorService.isRunning() ? 4 : 0)
                | (OverlayService.isRunning() ? 8 : 0)
                | ((AdbBridge.isReady() || PowerCollector.isRootGranted()) ? 16 : 0)
                | (shizVis ? 32 : 0)
                | (ShizukuBridge.isBinderAlive() ? 64 : 0)
                | (showSettings ? 128 : 0)
                | (activeTab == 1 ? 256 : 0)
                | (flowFullHw ? 512 : 0)
                | (I18n.isEn() ? 1024 : 0)
                | ((langMode & 3) << 11)
                | (alertNotif ? 8192 : 0);
        NativeCore.nativeUiSetPrefs(flags, overlayAlpha, (int) cachedPollMs);
    }

    private void requestRender() {
        if (!surfaceReady || renderH == null) return;
        if (renderBusy) { vsyncDirty = true; return; }
        renderBusy = true;
        renderH.post(renderOnce);
    }

    private final Runnable renderOnce = new Runnable() {
        @Override public void run() {
            try {
                if (surfaceReady) NativeCore.nativeUiRender(phaseMilli);
            } finally {
                renderBusy = false;
                if (vsyncDirty && surfaceReady && !vsyncScheduled) {
                    vsyncDirty = false;
                    renderBusy = true;
                    renderH.post(this);
                }
            }
        }
    };

    private void scheduleVsync() {
        if (!active || !surfaceReady) return;
        vsyncDirty = true;
        if (!vsyncScheduled) {
            vsyncScheduled = true;
            Choreographer.getInstance().postFrameCallback(vsyncCb);
        }
    }

    private final Choreographer.FrameCallback vsyncCb = new Choreographer.FrameCallback() {
        @Override public void doFrame(long frameTimeNanos) {
            vsyncScheduled = false;
            if (!active || !surfaceReady) { flinging = false; vsyncDirty = false; return; }
            if (flinging) {
                if (NativeCore.nativeUiTickFling() == 0) {
                    flinging = false;
                    scheduleDropHz();
                }
                vsyncDirty = true;
            }
            if (vsyncDirty && !renderBusy) {
                vsyncDirty = false;
                renderBusy = true;
                renderH.post(renderOnce);
            }
            if (flinging || vsyncDirty) {
                vsyncScheduled = true;
                Choreographer.getInstance().postFrameCallback(this);
            }
        }
    };

    // Adaptive eco energy-particle ticker: 100ms (10 FPS) charging, 200ms (5 FPS) idle battery.
    // Coalesces cleanly with telemetry poll so frames never collide back-to-back!
    private long animIntervalMs() {
        return animCharging ? 100L : 200L;
    }

    private void detectRefreshRates() {
        try {
            android.view.Display d = getWindowManager().getDefaultDisplay();
            if (d == null) return;
            float mx = 60f, mn = 1000f;
            for (android.view.Display.Mode m : d.getSupportedModes()) {
                float r = m.getRefreshRate();
                if (r > mx) mx = r;
                if (r < mn) mn = r;
            }
            maxRefreshRate = mx;
            minRefreshRate = (mn < 1000f && mn > 10f) ? mn : 60f;
        } catch (Throwable ignored) {}
    }

    // Dynamic display refresh rate: 120 Hz ONLY while touching/scrolling/flinging;
    // drops to 20 Hz (LTPO) or 60 Hz (non-LTPO) when static to slash OLED scanout power!
    private void applyTargetFrameRate() {
        float target;
        if (scrollHighHz || flinging) {
            target = maxRefreshRate;
        } else if (activeTab == 0 && !showSettings && hasFlow) {
            target = animCharging ? 10f : 5f;
        } else {
            target = 2f;
        }
        if (Math.abs(target - curReqFps) < 0.5f) return;
        curReqFps = target;
        // 1) Window preferredRefreshRate: unlocks maxHz during scroll, caps at minHz (60Hz) when static
        try {
            android.view.WindowManager.LayoutParams lp = getWindow().getAttributes();
            float winRate = (scrollHighHz || flinging) ? maxRefreshRate : Math.min(60f, minRefreshRate);
            if (Math.abs(lp.preferredRefreshRate - winRate) >= 0.5f) {
                lp.preferredRefreshRate = winRate;
                getWindow().setAttributes(lp);
            }
        } catch (Throwable ignored) {}
        // 2) Surface.setFrameRate (API 30+/31+): tells LTPO HWC exact frame cadence (e.g. 20 Hz static!)
        if (Build.VERSION.SDK_INT >= 30 && surfaceReady && surfaceView != null) {
            try {
                android.view.Surface s = surfaceView.getHolder().getSurface();
                if (s != null && s.isValid()) {
                    int compat = (scrollHighHz || flinging) ? 0 : 1; // DEFAULT vs FIXED_SOURCE
                    if (Build.VERSION.SDK_INT >= 31) {
                        s.setFrameRate(target, compat, 1); // CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS
                    } else {
                        s.setFrameRate(target, compat);
                    }
                }
            } catch (Throwable ignored) {}
        }
    }

    private void boostScrollHz() {
        if (mainH != null) mainH.removeCallbacks(dropRefreshCb);
        if (!scrollHighHz) {
            scrollHighHz = true;
            applyTargetFrameRate();
        }
    }

    private void scheduleDropHz() {
        if (mainH == null) return;
        mainH.removeCallbacks(dropRefreshCb);
        mainH.postDelayed(dropRefreshCb, 450L);
    }

    private final Runnable animTick = new Runnable() {
        @Override public void run() {
            if (!active || !surfaceReady || activeTab != 0 || showSettings || !hasFlow) return;
            long now = SystemClock.uptimeMillis();
            // Skip if poll just rendered within 90ms (avoids redundant double-frames!)
            if (now - lastPollRenderMs < 90L) {
                renderH.postDelayed(this, animIntervalMs());
                return;
            }
            int dt = lastAnimMs == 0 ? 100 : (int) Math.min(250L, now - lastAnimMs);
            lastAnimMs = now;
            phaseMilli = (phaseMilli + (dt * 55) / 100) % 1000;
            if (!flinging && !renderBusy) {
                renderBusy = true;
                try { NativeCore.nativeUiRender(phaseMilli); } finally { renderBusy = false; }
            }
            renderH.postDelayed(this, animIntervalMs());
        }
    };

    private void syncAnimLoop() {
        if (renderH == null) return;
        renderH.removeCallbacks(animTick);
        if (active && surfaceReady && activeTab == 0 && !showSettings && hasFlow) {
            lastAnimMs = SystemClock.uptimeMillis();
            renderH.postDelayed(animTick, animIntervalMs());
        }
    }

    // ---- SURFACE CALLBACKS ----

    @Override
    public void surfaceCreated(SurfaceHolder holder) {}

    @Override
    public void surfaceChanged(final SurfaceHolder holder, int format, final int width, final int height) {
        surfaceReady = true;
        renderH.post(new Runnable() {
            @Override public void run() {
                FontAtlas.ensureUploaded();
                NativeCore.nativeUiSetSurface(holder.getSurface(), width, height, topInsetPx, botInsetPx);
                pushPrefs();
                NativeCore.nativeUiRender(phaseMilli);
                syncAnimLoop();
                mainH.post(new Runnable() { @Override public void run() { curReqFps = -1f; applyTargetFrameRate(); } });
            }
        });
    }

    @Override
    public void surfaceDestroyed(SurfaceHolder holder) {
        surfaceReady = false;
        renderH.removeCallbacksAndMessages(null);
        renderH.post(new Runnable() {
            @Override public void run() { NativeCore.nativeUiSetSurface(null, 0, 0, 0, 0); }
        });
    }

    // ---- TOUCH DISPATCH TO PURE ASM ----

    @Override
    public boolean onTouchEvent(MotionEvent e) {
        int a = e.getActionMasked();
        if (a == MotionEvent.ACTION_DOWN || a == MotionEvent.ACTION_MOVE) {
            boostScrollHz();
        } else if (a == MotionEvent.ACTION_UP || a == MotionEvent.ACTION_CANCEL) {
            scheduleDropHz();
        }
        int act = (a == MotionEvent.ACTION_DOWN) ? 0 : (a == MotionEvent.ACTION_MOVE ? 1 : (a == MotionEvent.ACTION_UP ? 2 : 3));
        int res = NativeCore.nativeUiTouch(act, (int) e.getX(), (int) e.getY());
        if (res != 0) handleUiAction(res);
        return true;
    }

    private void handleUiAction(int act) {
        if (act >= 1020 && act <= 1100) {
            overlayAlpha = act - 1000;
            RebornePrefs.setOverlayAlpha(this, overlayAlpha);
            if (OverlayService.isRunning()) {
                startService(new Intent(this, OverlayService.class).setAction(OverlayService.ACTION_REFRESH_THEME));
            }
            requestRender();
            return;
        }
        switch (act) {
            case 1: case 3: handleShizukuTap(); break;
            case 2: case 18: toggleNotif(); break;
            case 4:
                flowDetailed = !flowDetailed;
                RebornePrefs.setFlowDetailed(this, flowDetailed);
                pushPrefs();
                requestRender();
                break;
            case 5:
                activeTab = 0; pushPrefs(); requestRender(); syncAnimLoop(); applyTargetFrameRate();
                break;
            case 6:
                activeTab = 1; pushPrefs(); refreshHistoryAsync(); refreshConsoAsync(false); syncAnimLoop(); applyTargetFrameRate();
                break;
            case 7: case 8: case 9: case 10:
                histRangeIdx = act - 7; refreshHistoryAsync();
                break;
            case 11: case 12: case 13:
                histMode = act - 11; refreshHistoryAsync();
                break;
            case 14:
                toast(I18n.t("Actualisation du bilan…", "Refreshing report…"));
                refreshHistoryAsync();
                refreshConsoAsync(true);
                break;
            case 15:
                try { startActivity(new Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)); } catch (Throwable ignored) {}
                break;
            case 16:
                amoled = !amoled;
                RebornePrefs.setAmoled(this, amoled);
                applyBarColors();
        detectRefreshRates();
                pushPrefs();
                requestRender();
                if (OverlayService.isRunning()) startService(new Intent(this, OverlayService.class).setAction(OverlayService.ACTION_REFRESH_THEME));
                pollH.post(new Runnable() { @Override public void run() { WidgetUpdater.updateAll(MainActivity.this, lastSnap); } });
                break;
            case 17:
                if (OverlayService.isRunning()) {
                    RebornePrefs.setOverlayEnabled(this, false);
                    stopService(new Intent(this, OverlayService.class));
                } else reqOverlay();
                mainH.postDelayed(new Runnable() { @Override public void run() { pushPrefs(); requestRender(); } }, 200);
                break;
            case 19: case 20: case 21:
                cachedPollMs = (act == 19) ? 500L : (act == 20 ? 1000L : 2000L);
                RebornePrefs.setPollIntervalMs(this, cachedPollMs);
                pushPrefs(); requestRender();
                if (active && pollH != null) {
                    pollH.removeCallbacksAndMessages(null);
                    final int g = ++pollGen;
                    pollH.post(new Runnable() { @Override public void run() { runPollTick(g); } });
                }
                break;
            case 22:
                ClipboardManager cb = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
                if (cb != null) { cb.setPrimaryClip(ClipData.newPlainText("Reborne ADB", AdbBridge.ADB_COMMAND)); toast(I18n.t("Commande ADB copiée !", "ADB command copied!")); }
                break;
            case 23:
                HistoryStore.get(this).clear();
                toast(I18n.t("Historique vidé (0 Ko)", "History cleared (0 KB)"));
                if (activeTab == 1) refreshHistoryAsync();
                break;
            case 24: pinWidget(WidgetMiniProvider.class); break;
            case 25: pinWidget(WidgetFullProvider.class); break;
            case 26:
                flinging = false;
                scheduleVsync();
                break;
            case 28:
                flinging = true;
                scheduleVsync();
                break;
            case 29:
                flowFullHw = !flowFullHw;
                RebornePrefs.setFlowFullHw(this, flowFullHw);
                if (flowFullHw && !flowDetailed) {
                    flowDetailed = true;
                    RebornePrefs.setFlowDetailed(this, true);
                }
                pushPrefs();
                requestRender();
                break;
            case 30: case 31: case 32:
                langMode = act - 30;
                RebornePrefs.setLangMode(this, langMode);
                I18n.sync(this);
                pushPrefs();
                if (lastSnap != null) pushTelemetry(lastSnap);
                requestRender();
                if (OverlayService.isRunning()) startService(new Intent(this, OverlayService.class).setAction(OverlayService.ACTION_REFRESH_THEME));
                if (pollH != null) {
                    final int genNow = ++pollGen;
                    pollH.removeCallbacksAndMessages(null);
                    pollH.post(new Runnable() { @Override public void run() { runPollTick(genNow); } });
                }
                if (activeTab == 1) refreshConsoAsync(true);
                break;
            case 33:
                alertNotif = !alertNotif;
                RebornePrefs.setAlertNotifEnabled(this, alertNotif);
                if (alertNotif && Build.VERSION.SDK_INT >= 33
                        && checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED) {
                    requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"}, 702);
                }
                if (!alertNotif) MonitorService.cancelAlertNotification(this);
                else if (lastSnap != null) MonitorService.syncAlertNotification(this, lastSnap);
                pushPrefs();
                requestRender();
                break;
            case 40: case 41: case 42: case 43: case 44: case 45: case 46: case 47:
                int cIdx = act - 40;
                selectedCompIdx = (selectedCompIdx == cIdx) ? -1 : cIdx;
                if (lastConsoReport != null) {
                    pushConsoToNative(lastConsoReport);
                    requestRender();
                } else {
                    refreshConsoAsync(false);
                }
                break;
            case 48:
                selectedCompIdx = -1;
                if (lastConsoReport != null) {
                    pushConsoToNative(lastConsoReport);
                    requestRender();
                }
                break;
            case 27:
                flinging = false;
                showSettings = !showSettings;
                pushPrefs();
                requestRender();
                syncAnimLoop();
                applyTargetFrameRate();
                break;
        }
    }

    // ---- LIFECYCLE & POLLING ----

    @Override
    protected void onResume() {
        super.onResume();
        if (pendingOverlay) {
            pendingOverlay = false;
            if (Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(this)) startOverlay();
        }
        active = true;
        pushPrefs();
        final int gen = ++pollGen;
        pollH.removeCallbacksAndMessages(null);
        pollH.post(new Runnable() { @Override public void run() { runPollTick(gen); } });
        if (activeTab == 1) { refreshHistoryAsync(); refreshConsoAsync(false); }
        syncAnimLoop();
    }

    @Override
    protected void onPause() {
        active = false;
        flinging = false;
        scrollHighHz = false;
        if (mainH != null) mainH.removeCallbacks(dropRefreshCb);
        vsyncScheduled = false;
        Choreographer.getInstance().removeFrameCallback(vsyncCb);
        pollGen++;
        if (pollH != null) pollH.removeCallbacksAndMessages(null);
        if (renderH != null) renderH.removeCallbacks(animTick);
        if (lastSnap != null) RebornePrefs.cacheSnapshot(this, lastSnap);
        HistoryStore.get(this).flushNow();
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        ShizukuBridge.removeListener(this);
        AdbBridge.removeListener(this);
        active = false;
        pollGen++;
        if (pollH != null) pollH.removeCallbacksAndMessages(null);
        if (pollThread != null) pollThread.quitSafely();
        if (renderH != null) renderH.removeCallbacksAndMessages(null);
        if (renderThread != null) renderThread.quitSafely();
        if (collector != null) collector.close();
        super.onDestroy();
    }

    @Override
    public void onShizukuStateChanged() {
        pendingElevReset = true;
        if (active && activeTab == 1) refreshConsoAsync(true);
    }

    private void runPollTick(final int gen) {
        if (!active || gen != pollGen) return;
        initCollectors();
        if (pendingElevReset) { pendingElevReset = false; collector.resetElevation(); }
        TelemetrySnapshot s = collector.sample();
        lastSnap = s;
        pushTelemetry(s);
        pushPrefs();
        MonitorService.syncAlertNotification(this, s);

        long now = System.currentTimeMillis();
        if (now - lastWidgetMs >= 5000L) {
            lastWidgetMs = now;
            RebornePrefs.cacheSnapshot(this, s);
            WidgetUpdater.updateAll(this, s);
        }
        if (activeTab == 1 && now - lastHistMs >= 5000L) {
            lastHistMs = now;
            HistoryStore.get(this).pushToNativeUi(HIST_RANGES[histRangeIdx], histRangeIdx, histMode);
        }

        boolean flow = s.pInMw > 40 || Math.abs(s.pBatMw) > 20 || s.pSysMw > 20;
        animCharging = s.plugged && s.pInMw > 80;
        if (flow != hasFlow) { hasFlow = flow; }
        // Respect user's exact poll rate (0.5s / 1.0s / 2.0s) on both tabs;
        // coalesce animTick on Tab 0 so frames never collide back-to-back.
        if (activeTab == 0) syncAnimLoop();
        lastPollRenderMs = SystemClock.uptimeMillis();
        requestRender();

        if (active && gen == pollGen) {
            pollH.postDelayed(new Runnable() { @Override public void run() { runPollTick(gen); } }, cachedPollMs);
        }
    }

    private void refreshHistoryAsync() {
        if (pollH == null) return;
        pollH.post(new Runnable() {
            @Override public void run() {
                lastHistMs = System.currentTimeMillis();
                HistoryStore.get(MainActivity.this).pushToNativeUi(HIST_RANGES[histRangeIdx], histRangeIdx, histMode);
                requestRender();
            }
        });
    }

    private void pushConsoToNative(ConsumptionAnalyzer.Report r) {
        if (r == null) return;
        int sCnt = Math.min(8, r.subsystems.size());
        int aCnt = Math.min(8, r.apps.size());
        int sel = (selectedCompIdx >= 0 && selectedCompIdx < 8) ? selectedCompIdx : -1;
        List<ConsumptionAnalyzer.AppItem> compApps = (sel >= 0 && r.appsByComponent[sel] != null)
                ? r.appsByComponent[sel] : null;
        int cCnt = compApps != null ? Math.min(5, compApps.size()) : 0;
        int[] vals = new int[(sCnt + aCnt + cCnt) * 2];
        StringBuilder sb = new StringBuilder(768);
        String src = r.fromBatteryStats ? ("BatteryStats (" + r.sourceLabel + ") • " + Math.round(r.totalDrainMah) + " mAh")
                : (r.needsUsagePermission ? I18n.t("Autorisez l'accès utilisation pour voir vos applis", "Grant Usage Access to view per-app drain")
                : ("UsageStats 24h • ~" + Math.round(r.totalDrainMah) + " mAh"));
        sb.append(src).append('\0');
        for (int i = 0; i < sCnt; i++) {
            ConsumptionAnalyzer.SubItem it = r.subsystems.get(i);
            vals[i * 2] = (int) Math.round(it.mah * 10.0);
            vals[i * 2 + 1] = it.color;
            sb.append(it.label).append('\0');
        }
        for (int i = 0; i < aCnt; i++) {
            ConsumptionAnalyzer.AppItem a = r.apps.get(i);
            vals[(sCnt + i) * 2] = (int) Math.round(a.mah * 10.0);
            vals[(sCnt + i) * 2 + 1] = a.pct;
            sb.append(a.name).append('\0');
        }
        for (int i = 0; i < cCnt; i++) {
            ConsumptionAnalyzer.AppItem a = compApps.get(i);
            int cm = (int) Math.round(a.mah * 100.0); // centi-mAh for sub-0.1 mAh accuracy!
            vals[(sCnt + aCnt + i) * 2] = cm;
            vals[(sCnt + aCnt + i) * 2 + 1] = a.pct;
            sb.append(a.name).append('\0');
        }
        int fl = (r.fromBatteryStats ? 1 : 0) | (r.needsUsagePermission ? 2 : 0)
                | ((sel + 1) << 8) | ((cCnt & 15) << 12);
        NativeCore.nativeUiUpdateConso(fl, (int) Math.round(r.totalDrainMah * 10.0), sCnt, aCnt,
                vals, sb.toString().getBytes(StandardCharsets.UTF_8));
    }

    private void refreshConsoAsync(final boolean force) {
        Thread t = new Thread(new Runnable() {
            @Override public void run() {
                initCollectors();
                ConsumptionAnalyzer.Report r = consoAnalyzer.fetch(force);
                if (r == null) return;
                lastConsoReport = r;
                pushConsoToNative(r);
                requestRender();
                if (force) mainH.post(new Runnable() { @Override public void run() { toast(I18n.t("Bilan actualisé", "Report updated")); } });
            }
        }, "reborne-conso");
        t.setDaemon(true);
        t.start();
    }

    private void pushTelemetry(TelemetrySnapshot s) {
        boolean wlc = (s.pluggedType & BatteryManager.BATTERY_PLUGGED_WIRELESS) != 0
                || s.activeProtocol.contains("Sans-fil") || s.activeProtocol.contains("Wireless");
        boolean directPps = s.plugged && (s.activeProtocol.contains("PPS")
                || s.protocolBadges.contains("Charge Directe (2:1)") || s.protocolBadges.contains("Direct Charge (2:1)")
                || s.protocolBadges.contains("PD PPS Actif") || s.protocolBadges.contains("PD PPS Active"));
        SubsystemEstimator.Breakdown b = s.subsystems;
        long fl = (s.plugged ? 1L : 0L) | (wlc ? 2L : 0L) | (s.hasLiveVbus ? 4L : 0L)
                | (s.hasLiveInputCurrent ? 8L : 0L) | (s.pInEstimated ? 16L : 0L) | (s.pSysEstimated ? 32L : 0L)
                | (s.hasBuckOutput ? 64L : 0L) | (s.aiclActive ? 128L : 0L) | (s.isThrottled ? 256L : 0L)
                | (s.isEffPmicEstimated() ? 512L : 0L) | (s.vSysMeasured ? 1024L : 0L) | (directPps ? 2048L : 0L)
                | (b != null && b.calibrated ? 4096L : 0L)
                | (b != null && b.wifiActive ? 8192L : 0L)
                | (b != null && b.cellularActive ? 16384L : 0L)
                | (b != null && b.btOn ? 32768L : 0L)
                | (b != null && b.nfcOn ? 65536L : 0L)
                | (b != null && b.gpsOn ? 131072L : 0L);

        telBuf[0] = fl; telBuf[1] = s.vInUv; telBuf[2] = s.iInUa; telBuf[3] = s.pInMw;
        telBuf[4] = s.vInMaxUv; telBuf[5] = s.iInMaxUa; telBuf[6] = s.iInputLimitUa;
        telBuf[7] = s.rInMohm; telBuf[8] = s.rInMethod;
        telBuf[9] = s.vBatUv; telBuf[10] = s.iBatUa; telBuf[11] = s.iBatAvgUa; telBuf[12] = s.pBatMw;
        telBuf[13] = s.vOcvUv; telBuf[14] = s.rBatMohm; telBuf[15] = s.rBatMethod;
        telBuf[16] = s.pSysMw; telBuf[17] = s.pBatOutMw; telBuf[18] = s.pChgMw; telBuf[19] = s.pLossMw;
        telBuf[20] = s.effPmicPermille; telBuf[21] = s.effGlobalPermille;
        telBuf[22] = s.socPercent; telBuf[23] = s.tempDeciC; telBuf[24] = s.throttlePercent;
        telBuf[25] = Math.round(s.chargeRatePctPerHr * 10f); telBuf[26] = s.etaMinutes; telBuf[27] = s.vSysUv;
        telBuf[28] = s.chargeFullUah / 1000L; telBuf[29] = s.chargeDesignUah / 1000L;
        telBuf[30] = s.cycleCount; telBuf[31] = s.privilegeMode;
        if (b != null) {
            telBuf[32] = b.screenMw; telBuf[33] = b.cpuMw; telBuf[34] = b.modemMw; telBuf[35] = b.wifiMw;
            telBuf[36] = b.btMw; telBuf[37] = b.nfcMw; telBuf[38] = b.gpsSensorsMw; telBuf[39] = b.otherMw;
            telBuf[40] = b.cpuLoadPct; telBuf[41] = b.screenBrightnessPct;
        }
        telBuf[42] = Float.isNaN(s.tempCpuC) ? -9999 : Math.round(s.tempCpuC * 10f);
        telBuf[43] = Float.isNaN(s.tempGpuC) ? -9999 : Math.round(s.tempGpuC * 10f);
        telBuf[44] = Float.isNaN(s.tempPmicC) ? -9999 : Math.round(s.tempPmicC * 10f);
        telBuf[45] = Float.isNaN(s.tempPumpC) ? -9999 : Math.round(s.tempPumpC * 10f);
        telBuf[46] = Float.isNaN(s.tempQiC) ? -9999 : Math.round(s.tempQiC * 10f);
        telBuf[47] = Float.isNaN(s.tempSkinC) ? -9999 : Math.round(s.tempSkinC * 10f);
        telBuf[48] = s.cpuCurMhz;
        telBuf[49] = s.gpuCurMhz;
        telBuf[50] = s.gpuLoadPct;
        telBuf[51] = s.cpuBuckEffPct;
        telBuf[52] = s.pLossBuckMw;
        telBuf[53] = s.effBuckPermille;
        telBuf[54] = s.pLossPumpMw;
        telBuf[55] = s.effPumpPermille;
        telBuf[56] = s.pRtxMw;
        telBuf[57] = s.vRtxUv;
        if (s.brightnessMeasured) telBuf[0] |= 16777216L;
        if (s.gpuLoadEstimated) telBuf[0] |= 33554432L;
        if (s.cpuLoadMeasured) telBuf[0] |= 67108864L;
        if (s.rtxActive) telBuf[0] |= 134217728L;
        if (s.rtxMeasured) telBuf[0] |= 268435456L;
        if (s.rtxTransferring) telBuf[0] |= 536870912L;

        String tcpc = "USB-C", chgBuck = "", mainPmic = "", cpuBuck = "", dispBoost = "", pump = I18n.t("Aucune", "None"), fg = "Fuel Gauge", soc = "SoC", wlcC = I18n.t("Bobine Qi", "Qi Coil"), fastIc = "";
        boolean hasPump = false, hasWlc = false;
        StringBuilder chipsSb = new StringBuilder();
        for (TelemetrySnapshot.ChipInfo c : s.chips) {
            String rl = c.role.toLowerCase(Locale.US);
            String m = c.model.replace("Maxim ", "").replace("Renesas / IDT ", "IDT ").replace("NXP ", "")
                    .replace("SG Micro ", "").replace("Unisoc ", "").replace("Orient-Chip ", "")
                    .replace("Samsung ", "").replace("Qualcomm ", "").replace("MediaTek ", "")
                    .replace(" (Adaptive Fast Charge)", "");
            if (I18n.isEn()) {
                m = m.replace("Écran/LED", "Display/LED").replace("Écran/IO", "Display/IO")
                     .replace("Écran", "Display").replace("Rétroéclairage", "Backlight")
                     .replace("Contrôleur", "Controller");
            }
            if (rl.contains("usb-c") || rl.contains("tcpc")) tcpc = m;
            else if (rl.contains("direct") || rl.contains("pps")) { pump = m; hasPump = true; }
            else if (rl.contains("sans-fil") || rl.contains("wlc")) { wlcC = m; hasWlc = true; }
            else if (rl.contains("chargeur") && rl.contains("buck")) chgBuck = m;
            else if (rl.contains("pmic principal")) mainPmic = m;
            else if (rl.contains("régulateur cpu")) cpuBuck = m;
            else if (rl.contains("boost") || rl.contains("écran")) dispBoost = m;
            else if (rl.contains("rapide") || rl.contains("afc")) fastIc = m;
            else if (rl.contains("fuel") || rl.contains("jauge")) fg = m;
            else if (rl.contains("soc")) soc = m;

            String tmp = "";
            int tmpDeci = -9999;
            if ((rl.contains("buck") || rl.contains("usb-c") || rl.contains("tcpc") || rl.contains("pmic") || rl.contains("rapide")) && !Float.isNaN(s.tempPmicC)) {
                tmp = Fmt.f1(s.tempPmicC) + "°C"; tmpDeci = Math.round(s.tempPmicC * 10f);
            } else if ((rl.contains("direct") || rl.contains("pps") || rl.contains("pompe")) && !Float.isNaN(s.tempPumpC)) {
                tmp = Fmt.f1(s.tempPumpC) + "°C"; tmpDeci = Math.round(s.tempPumpC * 10f);
            } else if ((rl.contains("sans-fil") || rl.contains("wlc")) && !Float.isNaN(s.tempQiC)) {
                tmp = Fmt.f1(s.tempQiC) + "°C"; tmpDeci = Math.round(s.tempQiC * 10f);
            } else if ((rl.contains("boost") || rl.contains("écran")) && !Float.isNaN(s.tempDispC)) {
                tmp = Fmt.f1(s.tempDispC) + "°C"; tmpDeci = Math.round(s.tempDispC * 10f);
            } else if (rl.contains("fuel") || rl.contains("jauge")) {
                if (s.tempDeciC != 0) { tmp = Fmt.d1(s.tempDeciC) + "°C"; tmpDeci = s.tempDeciC; }
            } else if (rl.contains("soc") || rl.contains("plateforme")) {
                StringBuilder sb = new StringBuilder();
                float mx = -999f;
                if (!Float.isNaN(s.tempCpuC)) { sb.append("CPU ").append(Math.round(s.tempCpuC)).append("°C"); mx = s.tempCpuC; }
                if (!Float.isNaN(s.tempGpuC)) { if (sb.length() > 0) sb.append(" • "); sb.append("GPU ").append(Math.round(s.tempGpuC)).append("°C"); mx = Math.max(mx, s.tempGpuC); }
                if (!Float.isNaN(s.tempTpuC)) { if (sb.length() > 0) sb.append(" • "); sb.append("TPU ").append(Math.round(s.tempTpuC)).append("°C"); }
                if (sb.length() > 0) { tmp = sb.toString(); tmpDeci = Math.round(mx * 10f); }
            }
            String det = c.details == null ? "" : c.details;
            String dispRole = trChipRole(c.role);
            String dispModel = I18n.isEn() ? c.model.replace("Écran/LED", "Display/LED").replace("Écran/IO", "Display/IO")
                    .replace("Écran", "Display").replace("Rétroéclairage", "Backlight").replace("Contrôleur", "Controller")
                    .replace("Sans-fil", "Wireless") : c.model;
            if (I18n.isEn()) {
                det = det.replace("Régulateur CPU intégré", "Integrated CPU regulator").replace("Bus Interne", "Internal Bus");
            }
            chipsSb.append(dispRole).append('|').append(dispModel).append('|').append(det)
                   .append('|').append(tmp).append('|').append(tmpDeci).append('\n');
        }
        String buck = !chgBuck.isEmpty() ? chgBuck : (!mainPmic.isEmpty() ? mainPmic : "PMIC Buck");
        String pmicSys = (!chgBuck.isEmpty() && !mainPmic.isEmpty()) ? mainPmic : "";
        if (hasPump) telBuf[0] |= 262144L;
        if (!pmicSys.isEmpty()) telBuf[0] |= 524288L;
        if (!fastIc.isEmpty()) telBuf[0] |= 1048576L;
        if (!cpuBuck.isEmpty()) telBuf[0] |= 2097152L;
        if (!dispBoost.isEmpty()) telBuf[0] |= 4194304L;
        if (hasWlc || wlc || s.rtxActive) telBuf[0] |= 8388608L;

        StringBuilder chassisSb = new StringBuilder();
        if (!Float.isNaN(s.tempSkinC) || !Float.isNaN(s.tempDispC)) {
            chassisSb.append(I18n.t("Sondes châssis : ", "Chassis sensors: "));
            if (!Float.isNaN(s.tempSkinC)) chassisSb.append("Skin ").append(Fmt.f1(s.tempSkinC)).append("°C");
            if (!Float.isNaN(s.tempDispC)) {
                if (!Float.isNaN(s.tempSkinC)) chassisSb.append(" • ");
                chassisSb.append(I18n.t("Écran ", "Display ")).append(Fmt.f1(s.tempDispC)).append("°C");
            }
        }

        strBuilder.setLength(0);
        strBuilder.append(s.getModeLabel()).append('\0')                               // 0
                  .append(s.activeProtocol).append('\0')                               // 1
                  .append(s.throttleReason == null ? "" : s.throttleReason).append('\0') // 2
                  .append(s.statusStr).append('\0')                                    // 3
                  .append(s.techStr).append(I18n.t(" • Santé: ", " • Health: ")).append(s.healthStr).append('\0') // 4
                  .append(joinPipe(s.protocolBadges)).append('\0')                     // 5
                  .append(s.pdProfiles.isEmpty() ? "" : ("PDO: " + join(s.pdProfiles))).append('\0') // 6
                  .append(tcpc).append('\0').append(buck).append('\0').append(pump).append('\0')     // 7..9
                  .append(fg).append('\0').append(soc).append('\0').append(wlcC).append('\0')        // 10..12
                  .append(chipsSb).append('\0')                                        // 13
                  .append(AdbBridge.ADB_COMMAND).append('\0')                          // 14
                  .append(NativeCore.getArchBadge()).append(" • v").append(appVersion).append('\0') // 15
                  .append(chassisSb).append('\0')                                      // 16
                  .append(pmicSys).append('\0')                                        // 17
                  .append(cpuBuck).append('\0')                                        // 18
                  .append(dispBoost).append('\0')                                      // 19
                  .append(fastIc).append('\0')                                         // 20
                  .append('v').append(appVersion).append('\0');                        // 21

        NativeCore.nativeUiUpdateTelemetry(telBuf, strBuilder.toString().getBytes(StandardCharsets.UTF_8));
    }

    private static String join(List<String> l) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < l.size(); i++) { if (i > 0) sb.append(" • "); sb.append(l.get(i)); }
        return sb.toString();
    }

    private static String joinPipe(List<String> l) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < l.size(); i++) { if (i > 0) sb.append('|'); sb.append(l.get(i)); }
        return sb.toString();
    }

    private static String trChipRole(String role) {
        if (!I18n.isEn() || role == null) return role;
        if ("Contrôleur USB-C / PD".equals(role)) return "USB-C / PD Controller";
        if ("Chargeur Direct / PPS".equals(role)) return "Direct / PPS Charge Pump";
        if ("Fuel Gauge (Jauge)".equals(role)) return "Fuel Gauge IC";
        if ("Chargeur Sans-Fil (WLC)".equals(role)) return "Wireless Charger (WLC)";
        if ("PMIC Chargeur (Buck)".equals(role)) return "Charger PMIC (Buck)";
        if ("PMIC Principal".equals(role)) return "Main PMIC";
        if ("PMIC Secondaire (Aux)".equals(role)) return "Sub-PMIC (Aux)";
        if ("PMIC Contrôle (ADC/RTC)".equals(role)) return "Control PMIC (ADC/RTC)";
        if ("Charge Rapide (AFC)".equals(role)) return "Fast Charge IC (AFC)";
        if ("Régulateur CPU (Buck)".equals(role)) return "CPU DVFS Buck Regulator";
        if ("Convertisseur Boost (Écran)".equals(role)) return "Display Boost / Backlight";
        if ("SoC / Plateforme".equals(role)) return "SoC / Platform";
        return role;
    }

    // ---- OS ACTIONS ----

    private void handleShizukuTap() {
        if (PowerCollector.isRootGranted()) {
            toast(I18n.t("Mode ROOT actif (UID 0)", "ROOT mode active (UID 0)"));
            pendingElevReset = true;
            return;
        }
        pendingElevReset = true;
        if (AdbBridge.isReady()) {
            toast(I18n.t("Tentative Root (sinon ADB UID ", "Trying Root (else ADB UID ") + AdbBridge.getUid() + ")…");
            return;
        }
        ShizukuBridge.tryRequestBinder(this);
        if (ShizukuBridge.isReady()) { toast(I18n.t("Shizuku actif", "Shizuku active")); return; }
        if (ShizukuBridge.isBinderAlive()) ShizukuBridge.requestPermission(102);
        else toast(I18n.t("Demande Root… (ou ouvrez ⚙ pour ADB)", "Requesting Root… (or open ⚙ for ADB)"));
    }

    private void toggleNotif() {
        if (MonitorService.isRunning()) {
            stopService(new Intent(this, MonitorService.class));
            mainH.postDelayed(new Runnable() { @Override public void run() { pushPrefs(); requestRender(); } }, 200);
            return;
        }
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 101);
            return;
        }
        startMonitor();
    }

    private void startMonitor() {
        Intent i = new Intent(this, MonitorService.class);
        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i); else startService(i);
        mainH.postDelayed(new Runnable() { @Override public void run() { pushPrefs(); requestRender(); } }, 200);
    }

    private void reqOverlay() {
        if (Build.VERSION.SDK_INT >= 23 && !Settings.canDrawOverlays(this)) {
            pendingOverlay = true;
            toast(I18n.t("Autorisez la superposition pour Reborne", "Grant overlay permission for Reborne"));
            try { startActivity(new Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + getPackageName()))); }
            catch (Throwable ignored) {}
            return;
        }
        startOverlay();
    }

    private void startOverlay() {
        Intent i = new Intent(this, OverlayService.class);
        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i); else startService(i);
    }

    private void pinWidget(Class<?> cls) {
        if (Build.VERSION.SDK_INT >= 26) {
            AppWidgetManager awm = AppWidgetManager.getInstance(this);
            if (awm != null && awm.isRequestPinAppWidgetSupported()) {
                awm.requestPinAppWidget(new ComponentName(this, cls), null, null);
                return;
            }
        }
        toast(I18n.t("Ajoutez le widget depuis votre écran d'accueil", "Add the widget from your home screen"));
    }

    @Override
    public void onRequestPermissionsResult(int req, String[] p, int[] r) {
        super.onRequestPermissionsResult(req, p, r);
        if (req == 101 && r.length > 0 && r[0] == PackageManager.PERMISSION_GRANTED) startMonitor();
    }

    private void toast(String s) { Toast.makeText(this, s, Toast.LENGTH_SHORT).show(); }
}
