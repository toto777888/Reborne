package com.reborne.power;

import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.Context;
import android.content.Intent;

/**
 * Full 4x2 Home Screen Widget ("Reborne Dashboard").
 */
public final class WidgetFullProvider extends AppWidgetProvider {
    @Override
    public void onUpdate(Context context, AppWidgetManager appWidgetManager, int[] appWidgetIds) {
        WidgetUpdater.updateAll(context, null);
    }

    @Override
    public void onReceive(Context context, Intent intent) {
        super.onReceive(context, intent);
        if (intent != null && WidgetUpdater.ACTION_WIDGET_REFRESH.equals(intent.getAction())) {
            PowerCollector pc = new PowerCollector(context);
            try {
                TelemetrySnapshot s = pc.sample();
                RebornePrefs.cacheSnapshot(context, s);
                WidgetUpdater.updateAll(context, s);
            } finally {
                pc.close();
            }
        }
    }
}
