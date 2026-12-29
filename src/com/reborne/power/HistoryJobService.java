package com.reborne.power;

import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;

/**
 * Ultra-lightweight OS-batched periodic sampler (15 min, zero WakeLock, persisted across reboots).
 * Keeps the 24-byte/min binary history continuous even when the UI and MonitorService are closed.
 */
public final class HistoryJobService extends JobService {
    private static final int JOB_ID = 7002;
    private static final long PERIOD_MS = 15L * 60_000L;

    public static void ensureScheduled(Context ctx) {
        try {
            Context app = ctx.getApplicationContext();
            JobScheduler js = (JobScheduler) app.getSystemService(Context.JOB_SCHEDULER_SERVICE);
            if (js == null) return;
            for (JobInfo j : js.getAllPendingJobs()) {
                if (j.getId() == JOB_ID) return;
            }
            JobInfo info = new JobInfo.Builder(JOB_ID, new ComponentName(app, HistoryJobService.class))
                    .setPeriodic(PERIOD_MS)
                    .setPersisted(true)
                    .build();
            js.schedule(info);
        } catch (Throwable ignored) {}
    }

    @Override
    public boolean onStartJob(final JobParameters params) {
        Thread t = new Thread(new Runnable() {
            @Override public void run() {
                PowerCollector pc = new PowerCollector(HistoryJobService.this);
                try {
                    TelemetrySnapshot snap = pc.sample();
                    HistoryStore.get(HistoryJobService.this).flushNow();
                    RebornePrefs.cacheSnapshot(HistoryJobService.this, snap);
                    WidgetUpdater.updateAll(HistoryJobService.this, snap);
                } catch (Throwable ignored) {
                } finally {
                    pc.close();
                    jobFinished(params, false);
                }
            }
        }, "reborne-hist-job");
        t.setDaemon(true);
        t.start();
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters params) {
        return false;
    }
}
