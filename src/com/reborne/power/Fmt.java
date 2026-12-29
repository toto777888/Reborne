package com.reborne.power;

/**
 * Zero-Formatter, zero-Locale integer fixed-point string formatters.
 * Eliminates ~90 String.format() Object[]/boxing allocations per second and shrinks DEX bytecode.
 */
final class Fmt {
    private Fmt() {}

    static String d1(long deci) {
        long a = Math.abs(deci);
        return (deci < 0 ? "-" : "") + (a / 10L) + "." + (a % 10L);
    }

    static String d2(long centi) {
        long a = Math.abs(centi);
        long f = a % 100L;
        return (centi < 0 ? "-" : "") + (a / 100L) + (f < 10 ? ".0" : ".") + f;
    }

    static String d3(long milli) {
        long a = Math.abs(milli);
        long f = a % 1000L;
        return (milli < 0 ? "-" : "") + (a / 1000L) + (f < 10 ? ".00" : (f < 100 ? ".0" : ".")) + f;
    }

    static String w(long mw) {
        long a = Math.abs(mw);
        return a >= 10_000L ? (d1((mw >= 0 ? mw + 50L : mw - 50L) / 100L) + " W")
                : (d2((mw >= 0 ? mw + 5L : mw - 5L) / 10L) + " W");
    }

    static String w1(long mw) { return d1((mw >= 0 ? mw + 50L : mw - 50L) / 100L) + "W"; }
    static String w2(long mw) { return d2((mw >= 0 ? mw + 5L : mw - 5L) / 10L) + "W"; }
    static String sw1(long mw) { return (mw >= 0 ? "+" : "") + w1(mw); }
    static String sw2(long mw) { return (mw >= 0 ? "+" : "") + w2(mw); }

    static String v1(long uv) { return d1((uv + 50_000L) / 100_000L) + "V"; }
    static String v2(long uv) { return d2((uv + 5_000L) / 10_000L) + "V"; }
    static String v3(long uv) { return d3((uv + 500L) / 1_000L) + " V"; }

    static String a2(long ua) { return d2((Math.abs(ua) + 5_000L) / 10_000L) + "A"; }

    static String cur(long ua) {
        long a = Math.abs(ua);
        return a >= 1_000_000L ? (d2((a + 5_000L) / 10_000L) + " A") : ((a / 1000L) + " mA");
    }

    static String f1(double v) { return d1(Math.round(v * 10.0)); }
    static String sf1(double v) { long d = Math.round(v * 10.0); return (d >= 0 ? "+" : "") + d1(d); }
}
