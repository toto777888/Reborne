package com.reborne.power;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;

import moe.shizuku.api.BinderContainer;

/**
 * Dual Binder receiver ContentProvider:
 *  - Accepts Shizuku's "sendBinder"
 *  - Accepts Reborne's standalone zero-Shizuku ADB daemon "sendAdbBinder"
 */
public final class ReborneShizukuProvider extends ContentProvider {
    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public Bundle call(String method, String arg, Bundle extras) {
        if (extras != null) {
            extras.setClassLoader(BinderContainer.class.getClassLoader());
            if (AdbServer.METHOD_SEND_ADB.equals(method)) {
                BinderContainer container = extras.getParcelable(ShizukuBridge.EXTRA_BINDER);
                if (container != null && container.binder != null) {
                    AdbBridge.onBinderReceived(container.binder);
                    Bundle reply = new Bundle();
                    reply.putParcelable(AdbServer.EXTRA_CLIENT_TOKEN, new BinderContainer(AdbBridge.getClientToken()));
                    return reply;
                }
            } else if (ShizukuBridge.METHOD_SEND_BINDER.equals(method)) {
                BinderContainer container = extras.getParcelable(ShizukuBridge.EXTRA_BINDER);
                if (container != null && container.binder != null) {
                    Context ctx = getContext();
                    String pkg = ctx != null ? ctx.getPackageName() : "com.reborne.power";
                    ShizukuBridge.onBinderReceived(container.binder, pkg);
                    return new Bundle();
                }
            }
        }
        return super.call(method, arg, extras);
    }

    @Override public Cursor query(Uri u, String[] p, String s, String[] sa, String so) { return null; }
    @Override public String getType(Uri u) { return null; }
    @Override public Uri insert(Uri u, ContentValues v) { return null; }
    @Override public int delete(Uri u, String s, String[] sa) { return 0; }
    @Override public int update(Uri u, ContentValues v, String s, String[] sa) { return 0; }
}
