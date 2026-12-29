package com.reborne.power;

import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import android.os.IBinder;
import android.os.Parcel;
import android.os.ParcelFileDescriptor;
import android.os.RemoteException;

import java.io.InputStream;
import java.io.OutputStream;
import java.util.concurrent.CopyOnWriteArrayList;

import moe.shizuku.api.BinderContainer;

/**
 * Lightweight, zero-dependency Shizuku v11-v13 Binder IPC bridge.
 */
public final class ShizukuBridge {
    public static final String MANAGER_PKG = "moe.shizuku.privileged.api";
    public static final String EXTRA_BINDER = "moe.shizuku.privileged.api.intent.extra.BINDER";
    public static final String METHOD_SEND_BINDER = "sendBinder";

    private static final String DESC_SERVICE = "moe.shizuku.server.IShizukuService";
    private static final String DESC_REMOTE_PROCESS = "moe.shizuku.server.IRemoteProcess";
    private static final String DESC_APP = "moe.shizuku.server.IShizukuApplication";

    private static final int TX_GET_VERSION = 3;          // FIRST_CALL_TRANSACTION(1) + 2
    private static final int TX_GET_UID = 4;              // FIRST_CALL_TRANSACTION(1) + 3
    private static final int TX_NEW_PROCESS = 8;          // FIRST_CALL_TRANSACTION(1) + 7
    private static final int TX_ATTACH_APP_V12 = 14;      // FIRST_CALL_TRANSACTION(1) + 13
    private static final int TX_REQUEST_PERMISSION = 15;  // FIRST_CALL_TRANSACTION(1) + 14
    private static final int TX_CHECK_SELF_PERMISSION = 16; // FIRST_CALL_TRANSACTION(1) + 15
    private static final int TX_ATTACH_APP_V13 = 18;      // FIRST_CALL_TRANSACTION(1) + 17

    private static final int RP_GET_OUTPUT_STREAM = 1;
    private static final int RP_GET_INPUT_STREAM = 2;
    private static final int RP_DESTROY = 6;

    private static volatile IBinder serviceBinder;
    private static volatile int serverUid = -1;
    private static volatile int serverVersion = -1;
    private static volatile boolean permissionGranted = false;

    public interface Listener {
        void onShizukuStateChanged();
    }

    private static final CopyOnWriteArrayList<Listener> listeners = new CopyOnWriteArrayList<>();

    private static final Binder appBinder = new Binder() {
        @Override
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
            if (code == 2) { // bindApplication(Bundle data)
                data.enforceInterface(DESC_APP);
                if (data.readInt() != 0) {
                    Bundle b = Bundle.CREATOR.createFromParcel(data);
                    serverUid = b.getInt("shizuku:attach-reply-uid", serverUid);
                    serverVersion = b.getInt("shizuku:attach-reply-version", serverVersion);
                    permissionGranted = b.getBoolean("shizuku:attach-reply-permission-granted", permissionGranted);
                }
                notifyListeners();
                return true;
            } else if (code == 3) { // dispatchRequestPermissionResult(int requestCode, Bundle data)
                data.enforceInterface(DESC_APP);
                data.readInt(); // requestCode
                if (data.readInt() != 0) {
                    Bundle b = Bundle.CREATOR.createFromParcel(data);
                    permissionGranted = b.getBoolean("shizuku:request-permission-reply-allowed", false);
                }
                notifyListeners();
                return true;
            }
            return super.onTransact(code, data, reply, flags);
        }
    };

    private ShizukuBridge() {}

    public static void addListener(Listener l) {
        if (l != null && !listeners.contains(l)) listeners.add(l);
    }

    public static void removeListener(Listener l) {
        listeners.remove(l);
    }

    private static void notifyListeners() {
        for (Listener l : listeners) {
            try { l.onShizukuStateChanged(); } catch (Throwable ignored) {}
        }
    }

    public static boolean isManagerInstalled(Context ctx) {
        try {
            ctx.getPackageManager().getPackageInfo(MANAGER_PKG, 0);
            return true;
        } catch (Throwable t) {
            return false;
        }
    }

    public static boolean isBinderAlive() {
        IBinder b = serviceBinder;
        return b != null && b.pingBinder();
    }

    public static boolean isReady() {
        if (!isBinderAlive()) return false;
        if (permissionGranted) return true;
        permissionGranted = checkSelfPermissionInternal();
        return permissionGranted;
    }

    public static int getServerUid() {
        return serverUid;
    }

    public static void onBinderReceived(IBinder binder, String packageName) {
        if (binder == null || !binder.pingBinder()) return;
        serviceBinder = binder;
        try {
            binder.linkToDeath(() -> {
                serviceBinder = null;
                permissionGranted = false;
                serverUid = -1;
                notifyListeners();
            }, 0);
        } catch (Throwable ignored) {}

        attachApplication(binder, packageName);
        if (serverVersion <= 0) serverVersion = queryInt(binder, TX_GET_VERSION, -1);
        if (serverUid < 0) serverUid = queryInt(binder, TX_GET_UID, -1);
        permissionGranted = checkSelfPermissionInternal();
        notifyListeners();
    }

    /**
     * Proactively tries to fetch binder from Shizuku Manager's ContentProvider if not yet pushed.
     */
    public static void tryRequestBinder(Context ctx) {
        if (isBinderAlive()) return;
        try {
            Bundle reply = ctx.getContentResolver().call(
                    Uri.parse("content://" + MANAGER_PKG + ".shizuku"),
                    "getBinder", null, null);
            if (reply != null) {
                reply.setClassLoader(BinderContainer.class.getClassLoader());
                BinderContainer bc = reply.getParcelable(EXTRA_BINDER);
                if (bc != null && bc.binder != null) {
                    onBinderReceived(bc.binder, ctx.getPackageName());
                    return;
                }
            }
        } catch (Throwable ignored) {}
        // Some versions respond to sendBinder request from client
        try {
            Bundle args = new Bundle();
            args.putString("packageName", ctx.getPackageName());
            ctx.getContentResolver().call(
                    Uri.parse("content://" + MANAGER_PKG + ".shizuku"),
                    METHOD_SEND_BINDER, null, args);
        } catch (Throwable ignored) {}
    }

    private static void attachApplication(IBinder binder, String pkg) {
        // Try v13 attachApplication(IBinder, Bundle) first
        Parcel data = Parcel.obtain();
        Parcel reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(DESC_SERVICE);
            data.writeStrongBinder(appBinder);
            Bundle args = new Bundle();
            args.putInt("shizuku:attach-api-version", 13);
            args.putString("shizuku:attach-package-name", pkg);
            data.writeInt(1);
            args.writeToParcel(data, 0);
            if (binder.transact(TX_ATTACH_APP_V13, data, reply, 0)) {
                reply.readException();
                return;
            }
        } catch (Throwable t) {
            android.util.Log.w("ReborneShizuku", "attachV13 failed: " + t);
        } finally {
            reply.recycle();
            data.recycle();
        }
        // Fallback v11/12 attachApplication(IBinder, String)
        data = Parcel.obtain();
        reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(DESC_SERVICE);
            data.writeStrongBinder(appBinder);
            data.writeString(pkg);
            binder.transact(TX_ATTACH_APP_V12, data, reply, 0);
            reply.readException();
        } catch (Throwable t) {
            android.util.Log.w("ReborneShizuku", "attachV12 failed: " + t);
        } finally {
            reply.recycle();
            data.recycle();
        }
    }

    private static int queryInt(IBinder binder, int txCode, int defVal) {
        Parcel data = Parcel.obtain();
        Parcel reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(DESC_SERVICE);
            if (binder.transact(txCode, data, reply, 0)) {
                reply.readException();
                return reply.readInt();
            }
        } catch (Throwable t) {
            android.util.Log.w("ReborneShizuku", "queryPfd(" + txCode + ") failed: " + t);
        } finally {
            reply.recycle();
            data.recycle();
        }
        return defVal;
    }

    private static boolean checkSelfPermissionInternal() {
        IBinder b = serviceBinder;
        if (b == null || !b.pingBinder()) return false;
        Parcel data = Parcel.obtain();
        Parcel reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(DESC_SERVICE);
            if (b.transact(TX_CHECK_SELF_PERMISSION, data, reply, 0)) {
                reply.readException();
                return reply.readInt() != 0;
            }
        } catch (Throwable t) {
            android.util.Log.w("ReborneShizuku", "checkSelfPerm failed: " + t);
        } finally {
            reply.recycle();
            data.recycle();
        }
        return false;
    }

    public static void requestPermission(int requestCode) {
        IBinder b = serviceBinder;
        if (b == null || !b.pingBinder()) return;
        Parcel data = Parcel.obtain();
        Parcel reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(DESC_SERVICE);
            data.writeInt(requestCode);
            b.transact(TX_REQUEST_PERMISSION, data, reply, 0);
            reply.readException();
        } catch (Throwable t) {
            android.util.Log.w("ReborneShizuku", "requestPerm failed: " + t);
        } finally {
            reply.recycle();
            data.recycle();
        }
    }

    public static void openManagerApp(Context ctx) {
        try {
            Intent intent = ctx.getPackageManager().getLaunchIntentForPackage(MANAGER_PKG);
            if (intent != null) {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                ctx.startActivity(intent);
            }
        } catch (Throwable ignored) {}
    }

    public static final class RemoteProc {
        private final IBinder binder;
        public final InputStream stdout;
        public final OutputStream stdin;

        RemoteProc(IBinder binder, InputStream stdout, OutputStream stdin) {
            this.binder = binder;
            this.stdout = stdout;
            this.stdin = stdin;
        }

        public boolean isAlive() {
            return binder != null && binder.pingBinder();
        }

        public void destroy() {
            try { if (stdin != null) stdin.close(); } catch (Throwable ignored) {}
            try { if (stdout != null) stdout.close(); } catch (Throwable ignored) {}
            if (binder == null) return;
            Parcel data = Parcel.obtain();
            Parcel reply = Parcel.obtain();
            try {
                data.writeInterfaceToken(DESC_REMOTE_PROCESS);
                binder.transact(RP_DESTROY, data, reply, 0);
            } catch (Throwable ignored) {
            } finally {
                reply.recycle();
                data.recycle();
            }
        }
    }

    public static RemoteProc newProcess(String[] cmd) {
        IBinder b = serviceBinder;
        if (b == null || !b.pingBinder() || !isReady()) return null;
        Parcel data = Parcel.obtain();
        Parcel reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(DESC_SERVICE);
            data.writeStringArray(cmd);
            data.writeStringArray(null);
            data.writeString(null);
            if (!b.transact(TX_NEW_PROCESS, data, reply, 0)) return null;
            reply.readException();
            IBinder procBinder = reply.readStrongBinder();
            if (procBinder == null) return null;

            ParcelFileDescriptor inFd = queryPfd(procBinder, RP_GET_INPUT_STREAM);
            ParcelFileDescriptor outFd = queryPfd(procBinder, RP_GET_OUTPUT_STREAM);
            if (inFd == null || outFd == null) {
                try { if (inFd != null) inFd.close(); } catch (Throwable ignored) {}
                try { if (outFd != null) outFd.close(); } catch (Throwable ignored) {}
                return null;
            }
            return new RemoteProc(
                    procBinder,
                    new ParcelFileDescriptor.AutoCloseInputStream(inFd),
                    new ParcelFileDescriptor.AutoCloseOutputStream(outFd));
        } catch (Throwable t) {
            android.util.Log.w("ReborneShizuku", "newProcess failed: " + t);
            return null;
        } finally {
            reply.recycle();
            data.recycle();
        }
    }

    private static ParcelFileDescriptor queryPfd(IBinder procBinder, int txCode) {
        Parcel data = Parcel.obtain();
        Parcel reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(DESC_REMOTE_PROCESS);
            if (procBinder.transact(txCode, data, reply, 0)) {
                reply.readException();
                if (reply.readInt() != 0) {
                    return ParcelFileDescriptor.CREATOR.createFromParcel(reply);
                }
            }
        } catch (Throwable t) {
            android.util.Log.w("ReborneShizuku", "queryPfd(" + txCode + ") failed: " + t);
        } finally {
            reply.recycle();
            data.recycle();
        }
        return null;
    }
}
