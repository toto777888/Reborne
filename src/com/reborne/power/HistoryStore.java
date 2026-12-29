package com.reborne.power;

import android.content.Context;

import java.io.File;
import java.io.RandomAccessFile;
import java.util.TimeZone;

/**
 * Ultra-optimized 24-byte/min binary ring-buffer history store (max 241 KB = 7 days).
 * Packing & mmap time-bucketed queries execute in pure ASM with zero Java heap allocations.
 */
public final class HistoryStore {
    public static final int RECORD_BYTES = 24;
    public static final int HEADER_BYTES = 16;
    public static final int MAX_RECORDS = 10080;
    private static final int MAX_BINS = 120;
    private static final int MAGIC = 0x52424E31;

    private static HistoryStore instance;
    private final File file;
    private final byte[] recBuf = new byte[RECORD_BYTES];
    private final byte[] hdrBuf = new byte[HEADER_BYTES];
    private final long[] packFields = new long[13];
    private final int[] flatBuf = new int[(MAX_BINS + 1) * 12];

    private long bucketStartMs = 0L;
    private int samples = 0;
    private long sumInMw, sumBatMw, sumSysMw;
    private long sumScreenMw, sumCpuMw, sumModemMw, sumWifiBtMw, sumOtherMw;
    private long sumSoc, sumTempDeciC, sumEff;
    private boolean lastPlugged = false, hadFirstFlush = false;

    public static synchronized HistoryStore get(Context ctx) {
        if (instance == null) instance = new HistoryStore(ctx.getApplicationContext());
        return instance;
    }

    private HistoryStore(Context ctx) {
        this.file = new File(ctx.getFilesDir(), "reborne_hist.bin");
    }

    public synchronized void recordTick(TelemetrySnapshot s) {
        if (s == null) return;
        long now = System.currentTimeMillis();
        if (bucketStartMs == 0L) { bucketStartMs = now; lastPlugged = s.plugged; }
        // If process slept / paused > 2 min since previous bucket start, flush stale bucket at its own time first!
        if (samples > 0 && now - bucketStartMs > 120_000L) {
            flushBucket(bucketStartMs + 60_000L);
            bucketStartMs = now;
            lastPlugged = s.plugged;
        }
        if (s.plugged != lastPlugged && samples > 0) { flushBucket(now); lastPlugged = s.plugged; }

        sumInMw += Math.max(0L, s.pInMw);
        sumBatMw += s.pBatMw;
        sumSysMw += Math.max(0L, s.pSysMw);
        if (s.subsystems != null) {
            sumScreenMw += s.subsystems.screenMw;
            sumCpuMw += s.subsystems.cpuMw;
            sumModemMw += s.subsystems.modemMw;
            sumWifiBtMw += (s.subsystems.wifiMw + s.subsystems.btMw);
            sumOtherMw += (s.subsystems.nfcMw + s.subsystems.gpsSensorsMw + s.subsystems.otherMw);
        }
        sumSoc += s.socPercent;
        sumTempDeciC += s.tempDeciC;
        long eff = s.effPmicPermille >= 0 ? s.effPmicPermille : Math.max(0L, s.effGlobalPermille);
        sumEff += (eff / 10L);
        samples++;

        if (now - bucketStartMs >= (hadFirstFlush ? 60_000L : 4_000L)) {
            flushBucket(now);
            hadFirstFlush = true;
        }
    }

    public synchronized void flushNow() {
        if (samples > 0) {
            flushBucket(System.currentTimeMillis());
            hadFirstFlush = true;
        }
    }

    public synchronized void clear() {
        if (file.exists()) file.delete();
        samples = 0;
        bucketStartMs = 0L;
        hadFirstFlush = false;
    }

    private void flushBucket(long nowMs) {
        if (samples <= 0) return;
        int n = samples;
        packFields[0] = nowMs / 1000L;
        packFields[1] = clampShort((sumInMw / n) / 10L);
        packFields[2] = clampShort((sumBatMw / n) / 10L);
        packFields[3] = clampU16((sumSysMw / n) / 10L);
        packFields[4] = clampU16(sumScreenMw / n);
        packFields[5] = clampU16(sumCpuMw / n);
        packFields[6] = clampU16(sumModemMw / n);
        packFields[7] = clampU16(sumWifiBtMw / n);
        packFields[8] = clampU16(sumOtherMw / n);
        packFields[9] = Math.max(0, Math.min(100, (int) (sumSoc / n)));
        packFields[10] = Math.max(-100, Math.min(127, (int) Math.round((sumTempDeciC / (double) n) / 5.0)));
        packFields[11] = Math.max(0, Math.min(100, (int) (sumEff / n)));
        packFields[12] = lastPlugged ? 1 : 0;

        NativeCore.packHistory24(packFields, recBuf);
        try (RandomAccessFile raf = new RandomAccessFile(file, "rw")) {
            int head = 0, count = 0;
            if (raf.length() >= HEADER_BYTES) {
                raf.seek(0); raf.readFully(hdrBuf);
                if (getInt(hdrBuf, 0) == MAGIC) {
                    head = getInt(hdrBuf, 4); count = getInt(hdrBuf, 8);
                    if (head < 0 || head >= MAX_RECORDS) head = 0;
                    if (count < 0 || count > MAX_RECORDS) count = 0;
                }
            }
            raf.seek(HEADER_BYTES + (long) head * RECORD_BYTES);
            raf.write(recBuf, 0, RECORD_BYTES);
            head = (head + 1) % MAX_RECORDS;
            if (count < MAX_RECORDS) count++;
            putInt(hdrBuf, 0, MAGIC); putInt(hdrBuf, 4, head); putInt(hdrBuf, 8, count); putInt(hdrBuf, 12, MAX_RECORDS);
            raf.seek(0); raf.write(hdrBuf, 0, HEADER_BYTES);
        } catch (Throwable ignored) {}

        bucketStartMs = nowMs;
        samples = 0;
        sumInMw = sumBatMw = sumSysMw = sumScreenMw = sumCpuMw = sumModemMw = sumWifiBtMw = sumOtherMw = sumSoc = sumTempDeciC = sumEff = 0L;
    }

    /** Zero-allocation direct push into the Pure-ASM UI Engine (with local timezone offset for exact HH:mm). */
    public synchronized void pushToNativeUi(long rangeSec, int rangeIdx, int mode) {
        long nowMs = System.currentTimeMillis();
        int nowSec = (int) (nowMs / 1000L);
        int winStart = nowSec - (int) rangeSec;
        int fileBytes = file.exists() ? (int) file.length() : 0;

        int bins = (fileBytes >= HEADER_BYTES + RECORD_BYTES)
                ? NativeCore.queryHistory(file.getAbsolutePath(), winStart, nowSec, MAX_BINS, flatBuf)
                : 0;
        if (bins < 0) bins = 0;

        int tzOffSec = TimeZone.getDefault().getOffset(nowMs) / 1000;
        for (int k = 0; k < bins; k++) flatBuf[k * 12] += tzOffSec;

        if (samples > 0 && bins <= MAX_BINS) {
            int o = bins * 12, n = samples;
            flatBuf[o] = nowSec + tzOffSec;
            flatBuf[o + 1] = (int) (sumInMw / n);
            flatBuf[o + 2] = (int) (sumBatMw / n);
            flatBuf[o + 3] = (int) (sumSysMw / n);
            flatBuf[o + 4] = (int) (sumScreenMw / n);
            flatBuf[o + 5] = (int) (sumCpuMw / n);
            flatBuf[o + 6] = (int) (sumModemMw / n);
            flatBuf[o + 7] = (int) (sumWifiBtMw / n);
            flatBuf[o + 8] = (int) (sumOtherMw / n);
            flatBuf[o + 9] = Math.max(0, Math.min(100, (int) (sumSoc / n)));
            flatBuf[o + 10] = (int) (sumTempDeciC / n);
            flatBuf[o + 11] = Math.max(0, Math.min(100, (int) (sumEff / n)));
            bins++;
        }
        NativeCore.nativeUiUpdateHistory(winStart + tzOffSec, nowSec + tzOffSec, bins, fileBytes, rangeIdx, mode, flatBuf);
    }

    private static short clampShort(long v) { return v > Short.MAX_VALUE ? Short.MAX_VALUE : (v < Short.MIN_VALUE ? Short.MIN_VALUE : (short) v); }
    private static int clampU16(long v) { return v < 0 ? 0 : (v > 65535 ? 65535 : (int) v); }
    private static void putInt(byte[] b, int o, int v) { b[o] = (byte) v; b[o+1] = (byte)(v>>>8); b[o+2] = (byte)(v>>>16); b[o+3] = (byte)(v>>>24); }
    private static int getInt(byte[] b, int o) { return (b[o]&0xFF)|((b[o+1]&0xFF)<<8)|((b[o+2]&0xFF)<<16)|((b[o+3]&0xFF)<<24); }
}
