package com.reborne.power;

import android.content.Context;
import java.util.Locale;

/**
 * Zero-allocation FR/EN localization helper (Auto follows system language; FR/EN overridable in Settings).
 */
public final class I18n {
    public static final int LANG_AUTO = 0;
    public static final int LANG_FR = 1;
    public static final int LANG_EN = 2;

    private static volatile boolean english = !Locale.getDefault().getLanguage().equalsIgnoreCase("fr");

    private I18n() {}

    public static boolean sync(Context ctx) {
        int mode = ctx != null ? RebornePrefs.getLangMode(ctx) : LANG_AUTO;
        boolean isEn;
        if (mode == LANG_FR) isEn = false;
        else if (mode == LANG_EN) isEn = true;
        else isEn = !Locale.getDefault().getLanguage().equalsIgnoreCase("fr");
        english = isEn;
        return isEn;
    }

    public static boolean isEn() { return english; }

    public static String t(String fr, String en) { return english ? en : fr; }
}
