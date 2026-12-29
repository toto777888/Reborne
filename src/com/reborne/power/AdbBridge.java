package com.reborne.power;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;

import java.util.concurrent.CopyOnWriteArrayList;

/**
 * Client-side Binder bridge to Reborne's standalone zero-Shizuku AdbServer (UID 2000).
 */
public final class AdbBridge {
    public static final String ADB_COMMAND =
            "adb shell 'CLASSPATH=$(pm path com.reborne.power | cut -d: -f2) setsid app_process / com.reborne.power.AdbServer </dev/null >/dev/null 2>&1 &'";

    private static volatile IBinder serverBinder;
    private static volatile int serverUid = -1;
    private static final Binder clientToken = new Binder();
    private static final CopyOnWriteArrayList<ShizukuBridge.Listener> listeners = new CopyOnWriteArrayList<>();

    private AdbBridge() {}

    public static IBinder getClientToken() {
        return clientToken;
    }

    public static void addListener(ShizukuBridge.Listener l) {
        if (l != null && !listeners.contains(l)) listeners.add(l);
    }

    public static void removeListener(ShizukuBridge.Listener l) {
        listeners.remove(l);
    }

    public static boolean isReady() {
        IBinder b = serverBinder;
        return b != null && b.pingBinder();
    }

    public static int getUid() {
        return serverUid;
    }

    public static void onBinderReceived(IBinder binder) {
        if (binder == null || !binder.pingBinder()) return;
        if (serverBinder == binder) return;
        final IBinder target = binder;
        serverBinder = target;
        try {
            target.linkToDeath(() -> {
                // Only clear if this exact binder is still the active one (prevents stale death wiping a new daemon!)
                if (serverBinder == target) {
                    serverBinder = null;
                    serverUid = -1;
                    notifyListeners();
                }
            }, 0);
        } catch (Throwable ignored) {}
        serverUid = queryInt(target, AdbServer.TX_PING, 2000);
        notifyListeners();
    }

    private static void notifyListeners() {
        for (ShizukuBridge.Listener l : listeners) {
            try { l.onShizukuStateChanged(); } catch (Throwable ignored) {}
        }
    }

    public static String discover() {
        return queryString(AdbServer.TX_DISCOVER);
    }

    public static String readLive() {
        return queryString(AdbServer.TX_READ_LIVE);
    }

    public static String fetchBatteryStats() {
        return queryString(AdbServer.TX_BATTERYSTATS);
    }

    private static int queryInt(IBinder b, int code, int def) {
        Parcel data = Parcel.obtain();
        Parcel reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(AdbServer.DESC);
            if (b.transact(code, data, reply, 0)) {
                reply.readException();
                return reply.readInt();
            }
        } catch (Throwable ignored) {
        } finally {
            reply.recycle();
            data.recycle();
        }
        return def;
    }

    private static String queryString(int code) {
        IBinder b = serverBinder;
        if (b == null || !b.pingBinder()) return null;
        Parcel data = Parcel.obtain();
        Parcel reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(AdbServer.DESC);
            if (b.transact(code, data, reply, 0)) {
                reply.readException();
                return reply.readString();
            }
        } catch (Throwable t) {
            return null;
        } finally {
            reply.recycle();
            data.recycle();
        }
        return null;
    }
}
