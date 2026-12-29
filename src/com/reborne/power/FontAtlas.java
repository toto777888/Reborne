package com.reborne.power;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.PorterDuff;
import android.graphics.Typeface;

import java.nio.ByteBuffer;

/**
 * One-shot startup rasterizer that bakes Android's crisp system Roboto & Roboto Mono
 * into an 8-bit anti-aliased alpha atlas for the pure ARM64-ASM UI renderer.
 * Runs ONCE (~8 ms), uploads into ASM .bss, and immediately recycles its 9 KB bitmap (0 B retained).
 */
public final class FontAtlas {
    public static final int STYLE_COUNT = 7;
    public static final int GLYPH_COUNT = 128;
    private static final int MAX_ATLAS_BYTES = 1024 * 1024; // 1 MB .bss cap
    private static final int CELL = 96;

    // Indices 95..127 (must match .Lutf8_tbl in reborne_font_arm64.s)
    private static final char[] EXTRA_CHARS = {
        '\u00E9', '\u00E8', '\u00EA', '\u00EB', '\u00E0', '\u00E2', '\u00E7', // 95..101: é è ê ë à â ç
        '\u00F9', '\u00FB', '\u00F4', '\u00EE', '\u00EF',                     // 102..106: ù û ô î ï
        '\u00C9', '\u00C8', '\u00CA', '\u00C0', '\u00C7',                     // 107..111: É È Ê À Ç
        '\u00B0', '\u03A9', '\u03B7', '\u2022', '\u2192', '\u00D7', '\u0394', // 112..118: ° Ω η • → × Δ
        '\u2212', '\u00B1', '\u2026', '\u26A0', '\u26A1', '\u2699', '\u21BB', // 119..125: − ± … ⚠ ⚡ ⚙ ↻
        '\u2713', '|'                                                         // 126..127: ✓ |
    };

    private static volatile boolean uploaded;

    private FontAtlas() {}

    public static void ensureUploaded() {
        if (uploaded || !NativeCore.hasNativeUi()) return;
        synchronized (FontAtlas.class) {
            if (uploaded) return;
            buildAndUpload();
            uploaded = true;
        }
    }

    private static void buildAndUpload() {
        Typeface sansBold = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD);
        Typeface sansReg  = Typeface.create(Typeface.SANS_SERIF, Typeface.NORMAL);
        Typeface monoReg  = Typeface.create(Typeface.MONOSPACE, Typeface.NORMAL);

        Typeface[] faces = { sansBold, sansBold, sansBold, sansReg, sansReg, sansBold, monoReg };
        float[] sizes    = { 58f,      44f,      34f,      31f,     26f,     24f,      27f     };

        Bitmap bmp = Bitmap.createBitmap(CELL, CELL, Bitmap.Config.ALPHA_8);
        Canvas cv = new Canvas(bmp);
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
        p.setColor(Color.WHITE);
        ByteBuffer rowBuf = ByteBuffer.allocate(CELL * CELL);
        byte[] cellPixels = rowBuf.array();

        byte[] atlas = new byte[MAX_ATLAS_BYTES];
        int[] metrics = new int[STYLE_COUNT * GLYPH_COUNT * 4];
        int[] ascents = new int[STYLE_COUNT];
        int cursor = 0;

        char[] chArr = new char[1];
        for (int s = 0; s < STYLE_COUNT; s++) {
            p.setTypeface(faces[s]);
            p.setTextSize(sizes[s]);
            Paint.FontMetricsInt fm = p.getFontMetricsInt();
            int asc = Math.max(8, -fm.ascent);
            ascents[s] = asc;
            int baseY = CELL - 20;
            int penX = 16;

            for (int g = 0; g < GLYPH_COUNT; g++) {
                char c = (g < 95) ? (char) (0x20 + g) : EXTRA_CHARS[g - 95];
                chArr[0] = c;
                int adv = Math.max(1, Math.round(p.measureText(chArr, 0, 1)));
                int mBase = (s * GLYPH_COUNT + g) * 4;

                if (c == ' ') {
                    metrics[mBase]     = 0;
                    metrics[mBase + 1] = 0;
                    metrics[mBase + 2] = 0;
                    metrics[mBase + 3] = adv;
                    continue;
                }

                cv.drawColor(0, PorterDuff.Mode.CLEAR);
                cv.drawText(chArr, 0, 1, penX, baseY, p);
                rowBuf.rewind();
                bmp.copyPixelsToBuffer(rowBuf);

                // Find tight non-zero alpha bounding box
                int minX = CELL, minY = CELL, maxX = -1, maxY = -1;
                for (int y = 0; y < CELL; y++) {
                    int row = y * CELL;
                    for (int x = 0; x < CELL; x++) {
                        if (cellPixels[row + x] != 0) {
                            if (x < minX) minX = x;
                            if (x > maxX) maxX = x;
                            if (y < minY) minY = y;
                            if (y > maxY) maxY = y;
                        }
                    }
                }

                if (maxX < minX) {
                    metrics[mBase]     = 0;
                    metrics[mBase + 1] = 0;
                    metrics[mBase + 2] = 0;
                    metrics[mBase + 3] = adv;
                    continue;
                }

                int gw = maxX - minX + 1;
                int gh = maxY - minY + 1;
                int need = gw * gh;
                if (cursor + need > MAX_ATLAS_BYTES) {
                    metrics[mBase]     = 0;
                    metrics[mBase + 1] = 0;
                    metrics[mBase + 2] = 0;
                    metrics[mBase + 3] = adv;
                    continue;
                }

                int off = cursor;
                for (int y = 0; y < gh; y++) {
                    System.arraycopy(cellPixels, (minY + y) * CELL + minX, atlas, cursor, gw);
                    cursor += gw;
                }

                int bx = minX - penX;
                int by = minY - baseY; // negative = above baseline
                metrics[mBase]     = off;
                metrics[mBase + 1] = (gw & 0xFFFF) | ((gh & 0xFFFF) << 16);
                metrics[mBase + 2] = (bx & 0xFFFF) | ((by & 0xFFFF) << 16);
                metrics[mBase + 3] = adv & 0xFFFF;
            }
        }

        bmp.recycle();
        NativeCore.nativeUiSetFontAtlas(atlas, cursor, metrics, ascents);
    }
}
