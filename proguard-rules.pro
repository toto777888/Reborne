-allowaccessmodification
-repackageclasses ''
-overloadaggressively
-mergeinterfacesaggressively
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
    public static int w(...);
}
-assumenosideeffects class java.lang.Throwable {
    public void printStackTrace(...);
}

# Manifest components
-keep public class com.reborn.power.MainActivity
-keep public class com.reborn.power.MonitorService
-keep public class com.reborn.power.OverlayService
-keep public class com.reborn.power.HistoryJobService
-keep public class com.reborn.power.RebornShizukuProvider
-keep public class com.reborn.power.WidgetMiniProvider
-keep public class com.reborn.power.WidgetFullProvider

# Standalone ADB daemon entry point (invoked via app_process)
-keep public class com.reborn.power.AdbServer {
    public static void main(java.lang.String[]);
}

# JNI native methods (bound by exact C/ASM symbol name)
-keep class com.reborn.power.NativeCore {
    public static native <methods>;
}

# Shizuku & ADB BinderContainer Parcelable (exact package & CREATOR required by Binder)
-keep class moe.shizuku.api.BinderContainer {
    public *;
    public static final android.os.Parcelable$Creator CREATOR;
}

-dontwarn java.lang.invoke.**
