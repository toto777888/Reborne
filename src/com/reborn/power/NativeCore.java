package com.reborn.power;

import android.view.Surface;
import java.nio.charset.StandardCharsets;

/**
 * Slim JNI bridge to the pure-Assembly native core + pure-ASM ANativeWindow UI engine.
 * Zero libc, zero Skia, zero EGL/GL.
 */
public final class NativeCore {
    public static final long SYSFS_ERR = Long.MIN_VALUE;

    private static volatile boolean loaded;
    private static volatile int archId;

    static {
        try {
            System.loadLibrary("reborn");
            archId = nativeGetArchId();
            loaded = (archId > 0);
        } catch (Throwable t) {
            loaded = false;
            archId = 0;
        }
    }

    private NativeCore() {}

    public static boolean hasNativeUi() { return loaded && archId == 1; }

    public static String getArchBadge() {
        switch (archId) {
            case 1: return "ARM64-ASM";
            case 2: return "ARMv7-ASM";
            case 3: return "x86_64-ASM";
            default: return "SAFE";
        }
    }

    public static long readSysfsLong(String path) {
        if (!loaded || path == null) return SYSFS_ERR;
        return nativeReadSysfsLong(path.getBytes(StandardCharsets.US_ASCII));
    }

    public static int readCpuLoadPct(int cores, long[] maxFreqs) {
        return loaded ? nativeReadCpuLoadPct(cores, maxFreqs) : -1;
    }

    public static void packHistory24(long[] fields13, byte[] out24) {
        if (loaded) nativePackHistory24(fields13, out24);
    }

    public static int queryHistory(String path, int winStartSec, int winEndSec, int maxBins, int[] outFlat) {
        if (!loaded || path == null || (archId != 1 && archId != 3)) return -1;
        return nativeQueryHistory(path.getBytes(StandardCharsets.US_ASCII), winStartSec, winEndSec, maxBins, outFlat);
    }

    public static boolean estimateSubsystems(int[] in18, int[] out11) {
        return loaded && (archId == 1 || archId == 3) && nativeEstimateSubsystems(in18, out11) == 0;
    }

    public static void computeTelemetry(long[] in, long[] out) {
        if (loaded && nativeComputeTelemetry(in, out) == 0) return;
        long pIn = Math.max(0L, (in[0] * in[1]) / 1_000_000_000L);
        long pBat = (in[5] * in[6]) / 1_000_000_000L;
        out[0] = pIn; out[1] = 0; out[2] = pBat;
        out[4] = pBat < 0 ? -pBat : 0L;
        out[3] = out[4];
        out[5] = -1; out[6] = -1; out[7] = -1;
        out[8] = -1; out[9] = 0; out[10] = -1; out[11] = 0;
    }

    public static native int nativeGetArchId();
    public static native long nativeReadSysfsLong(byte[] pathAscii);
    public static native int nativeReadCpuLoadPct(int coreCount, long[] maxFreqs);
    public static native void nativePackHistory24(long[] fields13, byte[] out24);
    public static native int nativeQueryHistory(byte[] pathAscii, int winStartSec, int winEndSec, int maxBins, int[] outFlat);
    public static native int nativeEstimateSubsystems(int[] in18, int[] out11);
    public static native void nativeComputeFlowPts(float x1, float y1, float x2, float y2, float phase, int flags, int count, float[] outPts);
    public static native int nativeComputeTelemetry(long[] in, long[] out);

    // Pure-ASM Native UI Engine (ANativeWindow RGBA_8888)
    public static native void nativeUiSetFontAtlas(byte[] pixels, int pixelLen, int[] metrics, int[] ascents);
    public static native void nativeUiSetSurface(Surface surface, int scrW, int scrH, int topPx, int botPx);
    public static native void nativeUiSetPrefs(int flags, int overlayAlpha, int pollMs);
    public static native void nativeUiUpdateTelemetry(long[] tel48, byte[] strPack);
    public static native void nativeUiUpdateHistory(int winStart, int winEnd, int count, int bytes, int rangeIdx, int mode, int[] flat);
    public static native void nativeUiUpdateConso(int flags, int totalDeciMah, int subCnt, int appCnt, int[] vals, byte[] labels);
    public static native void nativeUiRender(int phaseMilli);
    public static native int nativeUiTouch(int action, int rawX, int rawY);
    public static native int nativeUiTickFling();
}
