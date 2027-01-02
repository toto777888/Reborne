package com.reborne.power;

import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.BatteryManager;
import android.os.Build;
import android.os.PowerManager;
import android.os.SystemClock;

import java.io.BufferedReader;
import java.io.File;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Universal 3-tier power telemetry collector (Root -> Shizuku -> Direct ASM Sysfs / Android API).
 * Uses a single persistent shell pipe when elevated (zero fork overhead per tick) and delegates
 * all physics/resistance/efficiency computations to the pure-Assembly NativeCore.
 */
public final class PowerCollector {
    private static final String MARKER = "__REBORNE_END__";

    private static String buildLoopScript() {
        return "h(){ head -n1 \"$1\" 2>/dev/null;};P=/sys/class/power_supply;" +
            "gt(){ [ -r \"$1/trans_stat\" ]&&echo \"@GPU_TS:$(awk '/^[ *]*[0-9]+:/{f=$1;gsub(/[^0-9]/,\"\",f);if(f>0&&$NF~/^[0-9]+$/)printf \"%s:%s,\",f,$NF}' \"$1/trans_stat\" 2>/dev/null)\";};" +
            "while read c;do " +
            "if [ \"$c\" = D ];then " +
            "for d in $P/*;do [ -e \"$d\" ]||continue;echo \"@CHIP:${d##*/}|$(readlink -f \"$d\" 2>/dev/null)|$(cat \"$d/device/name\" 2>/dev/null)|$(cat \"$d/device/modalias\" 2>/dev/null)\";done;" +
            "for b in i2c platform spmi;do t=i2c;[ \"$b\" = platform ]&&t=plat;[ \"$b\" = spmi ]&&t=spmi;for drv in /sys/bus/$b/drivers/*;do [ -d \"$drv\" ]||continue;n=\"${drv##*/}\";" +
            "case \"$n\" in *chg*|*charg*|*fgu*|*fuel*|*gauge*|*pmic*|*typec*|*tcpc*|*usbpd*|*ucsi*|*afc*|*wlc*|*wireless*|*pump*|*sgm415*|*bq25*|*bq24*|*bq27*|*sy697*|*upm6*|*eta69*|*fan540*|*rt94*|*rt975*|*rt171*|*hl70*|*hl71*|*mp27*|*sc85*|*sc898*|*ln800*|*nu21*|*nu16*|*pca946*|*max77*|*max17*|*s2mu*|*s2mp*|*s2mg*|*s2asl*|*s2miw*|*s2dos*|*sm57*|*sm54*|*sm56*|*smb1*|*mt63*|*cw201*|*cw221*|*lc709*|*fusb30*|*ptn51*|*tusb32*|*husb31*|*wusb38*|*p941*|*p922*|*p938*|*stwlc*|*cps40*|*sc27xx-reg*|*sc27xx-pd*|*sc2730*|*cpudvfs*|*ocp813*|*tps651*|*sm5109*|*rt4801*|*ktz886*|*lm369*|*lm362*|*fan535*|*syr82*|*syr83*|*pm8*|*rpmh*reg*|*wled*|*oled*|*amoled*|*exynos-dsim*|*drmdsim*|*mdss*dsi*|*msm-dsi*|*mtk*disp*|*sprd*dpu*|qcom-spmi-gpio|spmi-temp-alarm|bcl_pmic5|rtc-pm8xxx|qcom-spmi-adc5) " +
            "mc=0;case \"$n\" in qcom-spmi-gpio|spmi-temp-alarm|bcl_pmic5|qpnp-amoled-regulator|rtc-pm8xxx|qcom-spmi-adc5) mc=1;;esac;" +
            "for ch in \"$drv\"/*;do cn=\"${ch##*/}\";case \"$cn\" in bind|unbind|uevent|module) continue;;esac;[ \"$t\" = i2c ]&&case \"$cn\" in [0-9]*-[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]);;*) continue;;esac;echo \"@DRV:$t|$n|$cn|$(readlink -f \"$ch\" 2>/dev/null)\";[ \"$mc\" = 0 ]&&break;done;;esac;done;done;" +
            "[ -e /sys/class/qcom-battery/charge_pump_enable ]&&echo \"@QCOM_BAT:pump\";" +
            "[ -e /sys/class/qcom-battery/wls_en ]&&echo \"@QCOM_BAT:wls\";" +
            "for bl in /sys/class/backlight/*;do [ -d \"$bl\" ]&&echo \"@BL_NAME:${bl##*/}|$(readlink -f \"$bl\" 2>/dev/null)\"&&break;done;" +
            AdbServer.pdCapCmd() + ";" +
            "[ ! -r $P/battery/charge_full ]&&" + AdbServer.learnedCapCmd() + ";" +
            "for cf in $P/battery/cycle_count $P/battery/battery_cycle $P/battery/batt_cycle $P/battery/fg_cycle $P/bms/cycle_count $P/maxfg/cycle_count;do [ -r \"$cf\" ]&&CV=$(h \"$cf\")&&[ \"$CV\" -gt 0 ] 2>/dev/null&&echo \"@BAT_CYCLE:$CV\"&&break;done;" +
            "[ -r /efs/FactoryApp/batt_discharge_level ]&&DL=$(h /efs/FactoryApp/batt_discharge_level)&&[ \"$DL\" -gt 0 ] 2>/dev/null&&echo \"@BAT_DISCH_LVL:$DL\";" +
            "for af in $P/battery/fg_asoc /efs/FactoryApp/asoc;do [ -r \"$af\" ]&&AV=$(h \"$af\")&&[ \"$AV\" -gt 0 ] 2>/dev/null&&echo \"@BAT_ASOC:$AV\"&&break;done;" +
            "[ -r /proc/stat ]&&echo \"@CPU_STAT:$(h /proc/stat)\";" +
            "echo " + MARKER + ";" +
            "elif [ \"$c\" = R ];then " +
            "for d in $P/*;do [ -r \"$d/uevent\" ]||continue;echo \"@PSY:${d##*/}\";cat \"$d/uevent\" 2>/dev/null;" +
            "for x in voltage_now current_now usb_type voltage_max input_current_limit constant_charge_current voltage_ocv;do [ -r \"$d/$x\" ]&&echo \"POWER_SUPPLY_$(echo $x|tr a-z A-Z)=$(h \"$d/$x\")\";done;done;" +
            "for f in resistance resistance_avg charge_details charging_speed charge_stage charge_limit constant_charge_current constant_charge_voltage chg_temp batt_inbat_voltage_ocv batt_current_ua_now batt_current_ua_avg battery_cycle siop_level wc_tx_en wc_tx_vout wc_tx_iout;do [ -r $P/battery/$f ]&&echo \"@BAT_$f:$(h $P/battery/$f)\";done;" +
            "for rf in $P/wireless/rtx $P/wlc/rtx /sys/class/qcom-battery/wls_tx_en $P/wireless/reverse_chg_mode $P/wireless/tx_enable $P/wireless/tx_mode $P/wireless/reverse_mode;do [ -r \"$rf\" ]&&RV=$(h \"$rf\")&&[ -n \"$RV\" ]&&[ \"$RV\" != 0 ]&&echo \"@WLC_RTX:$RV\"&&break;done;" +
            "[ -r $P/wireless/tx_vout ]&&echo \"@WLC_RTX_V:$(h $P/wireless/tx_vout)\";[ -r $P/wireless/tx_iout ]&&echo \"@WLC_RTX_I:$(h $P/wireless/tx_iout)\";[ -r $P/wireless/tx_power ]&&echo \"@WLC_RTX_P:$(h $P/wireless/tx_power)\";" +
            "for f in real_type pd_active quick_charge_type;do [ -r $P/usb/$f ]&&echo \"@USB_$f:$(h $P/usb/$f)\";done;" +
            "[ -r $P/usb/device/non_compliant_reasons ]&&echo \"@USB_non_compliant:$(h $P/usb/device/non_compliant_reasons)\";" +
            "[ -r /proc/stat ]&&echo \"@CPU_STAT:$(h /proc/stat)\";" +
            "for bl in /sys/class/backlight/*;do [ -d \"$bl\" ]||continue;b=$(h \"$bl/actual_brightness\");[ -z \"$b\" ]&&b=$(h \"$bl/brightness\");m=$(h \"$bl/max_brightness\");[ -n \"$b\" ]&&[ -n \"$m\" ]&&[ \"$m\" -gt 0 ] 2>/dev/null&&echo \"@BL:$b|$m\"&&break;done;" +
            "K=/sys/class/kgsl/kgsl-3d0;if [ -r $K/clock_mhz ];then echo \"@GPU_M:$(h $K/clock_mhz)|$(h $K/max_clock_mhz)|$(h $K/gpu_busy_percentage)\";" +
            "elif [ -r $K/gpubusy ];then echo \"@GPU_KGSL_BUSY:$(h $K/gpubusy)|$(h $K/max_gpuclk)\";" +
            "elif [ -r /sys/class/misc/mali0/device/cur_freq ];then g=/sys/class/misc/mali0/device;u=$(h \"$g/utilization\");[ -z \"$u\" ]&&u=$(h \"$g/gpu_busy_percentage\");mn=$(h \"$g/min_freq\");[ -z \"$mn\" ]&&mn=$(h \"$g/hint_min_freq\");echo \"@GPU_H:$(h \"$g/cur_freq\")|$(h \"$g/max_freq\")|$u|$mn\";gt \"$g\";" +
            "elif [ -r /sys/kernel/gpu/gpu_clock ];then echo \"@GPU_H:$(h /sys/kernel/gpu/gpu_clock)|$(h /sys/kernel/gpu/gpu_max_clock)|$(h /sys/kernel/gpu/gpu_busy)|$(h /sys/kernel/gpu/gpu_min_clock)\";" +
            "else for g in /sys/class/devfreq/*gpu* /sys/class/devfreq/*g3d* /sys/class/devfreq/*mali* /sys/class/devfreq/*pvr* /sys/class/devfreq/*rgx* /sys/class/devfreq/*gpufreq* /sys/devices/platform/*mali*;do [ -r \"$g/cur_freq\" ]||continue;u=$(h \"$g/device/utilization\");[ -z \"$u\" ]&&u=$(h \"$g/utilization\");[ -z \"$u\" ]&&u=$(h \"$g/gpu_busy_percentage\");echo \"@GPU_H:$(h \"$g/cur_freq\")|$(h \"$g/max_freq\")|$u|$(h \"$g/min_freq\")\";gt \"$g\";break;done;fi;" +
            "[ -r /sys/kernel/gpu/gpu_tmu ]&&echo \"@GPU_TMU:$(h /sys/kernel/gpu/gpu_tmu)\";" +
            "[ -r /sys/devices/virtual/sec/sec-ap-thermistor/temperature ]&&echo \"@CPU_SEC_T:$(h /sys/devices/virtual/sec/sec-ap-thermistor/temperature)\";" +
            "[ -r /sys/kernel/ged/hal/gpu_utilization ]&&echo \"@GPU_GED:$(h /sys/kernel/ged/hal/gpu_utilization)\";" +
            "echo " + MARKER + ";" +
            "elif [ \"$c\" = T ];then " +
            AdbServer.thermCmd() + ";" +
            "echo " + MARKER + ";elif [ \"$c\" = Q ];then break;fi;done\n";
    }

    private static final String PUMP_CSV =
            "pca946,bq259,sc855,sc856,sc857,ln800,nu210,rt975,upm672,div2,cp_master,cp_slave,charge_pump,charger_pump,s2asl,vooc";

    private static final String CHIP_CSV =
            "max77759tcpc|Maxim MAX77759 TCPC\nmax77759chrg|Maxim MAX77759 Buck-Boost\nmax77759|Maxim MAX77759 Buck-Boost\n" +
            "max77729|Maxim MAX77729 PMIC\nmax77705|Maxim MAX77705 PMIC\npca9468|NXP PCA9468 (Direct PPS)\n" +
            "google,cpm|Google CPM (Charging Power Mgr)\nbq25980|TI BQ25980 (Charge Pump)\nbq25890|TI BQ25890 Charger\n" +
            "sc8551|Southchip SC8551 (2:1)\nln8000|Lion Semi LN8000 (2:1)\nmt6360|MediaTek MT6360 PMIC\n" +
            "mt6375|MediaTek MT6375 PMIC\npm8350|Qualcomm PM8350B PMIC\nsmb1396|Qualcomm SMB1396 Charge Pump\n" +
            "p9412|Renesas / IDT P9412 (Qi 23W EPP)\np9415|Renesas / IDT P9415 (Qi EPP)\np9418|Renesas / IDT P9418 (Qi EPP)\n" +
            "p9221|Renesas / IDT P9221 (Qi EPP)\np9222|Renesas / IDT P9222 (Qi EPP)\np9382|Renesas / IDT P9382 (Qi 30W)\n" +
            "stwlc98|STMicro STWLC98 (Qi 50W EPP)\nstwlc88|STMicro STWLC88 (Qi 50W EPP)\nstwlc68|STMicro STWLC68 (Qi 15W EPP)\n" +
            "stwlc38|STMicro STWLC38 (Qi 15W)\ncps4038|ConvenientPower CPS4038 (Qi 50W)\ncps4035|ConvenientPower CPS4035 (Qi 30W)\n" +
            "nu1619|NuVolta NU1619 (Qi 15W)\nnu1668|NuVolta NU1668 (Qi 50W)\nmax20339|Maxim MAX20339 (OVP USB-C)\n" +
            "sgm4154|SG Micro SGM4154x Charger\nsgm4151|SG Micro SGM4151x Charger\nsy6970|Silergy SY6970 Charger\n" +
            "sy6974|Silergy SY6974 Charger\nupm6910|Unisemi UPM6910 Charger\nupm6720|Unisemi UPM6720 (2:1)\n" +
            "eta6937|ETA6937 Charger\nfan54015|Fairchild FAN54015 Charger\nbq2560|TI BQ2560x Charger\n" +
            "rt9467|Richtek RT9467 Charger\nrt9471|Richtek RT9471 Charger\nrt9759|Richtek RT9759 (2:1)\n" +
            "hl7005|Halo HL7005 Charger\nhl7139|Halo HL7139 (2:1)\nmp2731|MPS MP2731 Charger\nsc8989|Southchip SC89890 Charger\n" +
            "s2mu106-fuelgauge|Samsung S2MU106 Fuel Gauge\ns2mu106-usbpd|Samsung S2MU106 USB-C / PD\nusbpd-s2mu106|Samsung S2MU106 USB-C / PD\n" +
            "s2mu106-charger|Samsung S2MU106 Charger PMIC\ns2mu106|Samsung S2MU106 Charger PMIC\ns2mu005|Samsung S2MU005 Charger PMIC\n" +
            "s2mu205|Samsung S2MU205 Charger PMIC\nsm5714|Silicon Mitus SM5714 PMIC\n" +
            "s2mpu08|Samsung S2MPU08 Main PMIC\ns2mpu09|Samsung S2MPU09 Main PMIC\ns2mpu10|Samsung S2MPU10 Main PMIC\n" +
            "s2mpu11|Samsung S2MPU11 Main PMIC\ns2mpu12|Samsung S2MPU12 Main PMIC\ns2mpu13|Samsung S2MPU13 Main PMIC\n" +
            "s2mpu14|Samsung S2MPU14 Main PMIC\ns2mpu15|Samsung S2MPU15 Main PMIC\ns2mpb02|Samsung S2MPB02 Sub-PMIC\n" +
            "s2mpb03|Samsung S2MPB03 Sub-PMIC\n" +
            "fusb302|Onsemi FUSB302 TCPC\nrt1711|Richtek RT1711H TCPC\nrt1715|Richtek RT1715 TCPC\nptn5110|NXP PTN5110 TCPC\n" +
            "cw2015|CellWise CW2015 Fuel Gauge\ncw2217|CellWise CW2217 Fuel Gauge\nmax172|Maxim MAX172xx Fuel Gauge\n" +
            "max170|Maxim MAX170xx Fuel Gauge\nbq27|TI BQ27xxx Fuel Gauge\ngpio_afc|Samsung AFC Fast Charge\n" +
            "ocp8137|Orient-Chip OCP8137 Boost (Écran/LED)\nocp813|Orient-Chip OCP813x Boost (Écran)\n" +
            "tps65132|TI TPS65132 Bias (Écran)\nsm5109|Silicon Mitus SM5109 Bias (Écran)\nrt4801|Richtek RT4801 Bias (Écran)\n" +
            "ktz8866|Kinetic KTZ8866 Boost (Rétroéclairage)\nlm3697|TI LM3697 Boost (Rétroéclairage)\n" +
            "lm3627|TI LM3627x Boost (Écran/LED)\nfan53555|Fairchild FAN53555 Buck (CPU)\nsyr827|Silergy SYR827 Buck (CPU)\n" +
            "syr837|Silergy SYR837 Buck (CPU)\ns2mpg10|Samsung S2MPG10 Main PMIC\ns2mpg11|Samsung S2MPG11 Sub-PMIC (Écran/IO)\n" +
            "s2mpg12|Samsung S2MPG12 Main PMIC\ns2mpg13|Samsung S2MPG13 Sub-PMIC (Écran/IO)\ns2mpg14|Samsung S2MPG14 Main PMIC\n" +
            "s2mpg15|Samsung S2MPG15 Sub-PMIC (Écran/IO)\ns2dos05|Samsung S2DOS05 OLED Boost\ns2mps|Samsung S2MPS Main PMIC\n" +
            "pm8550|Qualcomm PM8550 Main PMIC\npm8450|Qualcomm PM8450 Main PMIC\npm8350|Qualcomm PM8350 Main PMIC\n" +
            "pmk8350|Qualcomm PMK8350 PMIC\nqti-oledb|Qualcomm OLED Boost\nspmi-wled|Qualcomm WLED Boost\n" +
            "mt6359|MediaTek MT6359 Main PMIC\nmt6363|MediaTek MT6363 Main PMIC\nmt6368|MediaTek MT6368 Sub-PMIC\n" +
            "mt6373|MediaTek MT6373 Sub-PMIC\nmax77826|Maxim MAX77826 PMIC/Boost";

    private final Context appCtx;
    private final BatteryManager batteryManager;
    private final PowerManager powerManager;
    private final SubsystemEstimator subsystemEstimator;
    private final HistoryStore historyStore;

    private final long[] asmIn = new long[16];
    private final long[] asmOut = new long[12];

    // Persistent elevated pipe
    private Process rootProc;
    private ShizukuBridge.RemoteProc shizukuProc;
    private OutputStream pipeOut;
    private BufferedReader pipeIn;
    private int activeMode = TelemetrySnapshot.MODE_ANDROID_API;
    private boolean rootChecked = false;
    private boolean rootAvailable = false;
    private static volatile boolean sRootGranted = false;
    private long lastPipeThermMs = 0L;
    private final Map<String, String> cachedPipeTherm = new HashMap<>();
    private final Map<Long, Long> prevGpuTransMs = new HashMap<>();
    private int prevGpuLoadEma = -1;
    private int cachedGpuMinMhz = 0;
    private int cachedGpuMaxMhz = 0;

    // Cached hardware discovery
    private final List<TelemetrySnapshot.ChipInfo> cachedChips = new ArrayList<>();
    private String cachedPdRevision = "";
    private final List<String> cachedPdProfiles = new ArrayList<>();
    private String cachedSocString = "";
    private long cachedLearnedFullUah = 0;
    private int cachedCycleCount = -1;
    private int cachedAsocPct = -1;
    private long emaEstFullUah = 0;
    private volatile boolean discoveryDone = false;
    private volatile boolean discoveryInFlight = false;

    // Resistance EMA & previous sample state
    private long prevVInUv = 0;
    private long prevIInUa = 0;
    private long prevRInMohm = 0;
    private long prevVBatUv = 0;
    private long prevIBatUa = 0;
    private long prevRBatMohm = 0;

    // Rate & unit auto-detection (keep Android API & Linux sysfs sign conventions strictly separate!)
    private int rateStartSoc = -1;
    private long rateStartMs = 0;
    private boolean batteryUsesMicroAmps = false;
    private boolean apiSignInverted = false;
    private boolean sysfsSignInverted = false;

    // Throttle hysteresis + wall-clock debounce state (prevents intermittent blinking at any poll rate!)
    private boolean throttledLatched = false;
    private long throttleHitSinceMs = 0L;
    private long throttleClearSinceMs = 0L;
    private int latchedThrottlePct = 0;
    private String latchedThrottleReason = "";
    private long emaVInUv = 0;
    private long emaIInUa = 0;

    public PowerCollector(Context ctx) {
        this.appCtx = ctx.getApplicationContext();
        this.batteryManager = (BatteryManager) appCtx.getSystemService(Context.BATTERY_SERVICE);
        this.powerManager = (PowerManager) appCtx.getSystemService(Context.POWER_SERVICE);
        this.subsystemEstimator = new SubsystemEstimator(appCtx);
        this.historyStore = HistoryStore.get(appCtx);
        buildFallbackHardwareInfo();
    }

    public static boolean isRootGranted() {
        return sRootGranted;
    }

    public synchronized void resetElevation() {
        closePipe();
        rootChecked = false;
        rootAvailable = false;
        sRootGranted = false;
        discoveryDone = false;
    }

    public synchronized void close() {
        closePipe();
    }

    private void closePipe() {
        try { if (pipeOut != null) { pipeOut.write("Q\n".getBytes(StandardCharsets.US_ASCII)); pipeOut.flush(); } } catch (Throwable ignored) {}
        try { if (pipeOut != null) pipeOut.close(); } catch (Throwable ignored) {}
        try { if (pipeIn != null) pipeIn.close(); } catch (Throwable ignored) {}
        if (rootProc != null) { try { rootProc.destroy(); } catch (Throwable ignored) {} }
        if (shizukuProc != null) { try { shizukuProc.destroy(); } catch (Throwable ignored) {} }
        pipeOut = null;
        pipeIn = null;
        rootProc = null;
        shizukuProc = null;
        activeMode = TelemetrySnapshot.MODE_ANDROID_API;
    }

    private boolean ensureRootPipe() {
        if (pipeOut != null && pipeIn != null && activeMode == TelemetrySnapshot.MODE_ROOT && rootProc != null) {
            if (isProcessAlive(rootProc)) return true;
            closePipe();
            sRootGranted = false;
        }
        if (rootChecked && !rootAvailable) return false;
        rootChecked = true;
        String suBin = findSuBinary();
        if (suBin == null) {
            rootAvailable = false;
            return false;
        }
        try {
            // Interactive root shell works universally on Magisk (/debug_ramdisk/su, /product/bin/su), KernelSU, APatch, SuperSU!
            Process p = new ProcessBuilder(suBin).redirectErrorStream(false).start();
            OutputStream os = p.getOutputStream();
            BufferedReader br = new BufferedReader(new InputStreamReader(p.getInputStream(), StandardCharsets.US_ASCII), 4096);
            os.write("id\n".getBytes(StandardCharsets.US_ASCII));
            os.write(buildLoopScript().getBytes(StandardCharsets.US_ASCII));
            os.write("D\n".getBytes(StandardCharsets.US_ASCII));
            os.flush();
            List<String> lines = readUntilMarker(br);
            boolean isUid0 = false;
            if (lines != null) {
                for (String l : lines) {
                    if (l.contains("uid=0")) { isUid0 = true; break; }
                }
            }
            if (isUid0 && lines != null && !lines.isEmpty()) {
                closePipe();
                rootProc = p;
                pipeOut = os;
                pipeIn = br;
                activeMode = TelemetrySnapshot.MODE_ROOT;
                rootAvailable = true;
                sRootGranted = true;
                parseDiscovery(lines);
                discoveryDone = true;
                return true;
            }
            p.destroy();
            rootAvailable = false;
            sRootGranted = false;
        } catch (Throwable ignored) {
            rootAvailable = false;
            sRootGranted = false;
        }
        return false;
    }

    private boolean ensureShizukuPipe() {
        if (pipeOut != null && pipeIn != null && activeMode != TelemetrySnapshot.MODE_ROOT && shizukuProc != null) {
            if (shizukuProc.isAlive()) return true;
            closePipe();
        }
        if (ShizukuBridge.isReady()) {
            try {
                ShizukuBridge.RemoteProc rp = ShizukuBridge.newProcess(new String[]{"sh"});
                if (rp != null) {
                    OutputStream os = rp.stdin;
                    BufferedReader br = new BufferedReader(new InputStreamReader(rp.stdout, StandardCharsets.US_ASCII), 4096);
                    os.write(buildLoopScript().getBytes(StandardCharsets.US_ASCII));
                    os.write("D\n".getBytes(StandardCharsets.US_ASCII));
                    os.flush();
                    List<String> lines = readUntilMarker(br);
                    if (lines != null) {
                        closePipe();
                        shizukuProc = rp;
                        pipeOut = os;
                        pipeIn = br;
                        activeMode = (ShizukuBridge.getServerUid() == 0)
                                ? TelemetrySnapshot.MODE_ROOT
                                : TelemetrySnapshot.MODE_SHIZUKU;
                        parseDiscovery(lines);
                        discoveryDone = true;
                        return true;
                    }
                    rp.destroy();
                }
            } catch (Throwable ignored) {}
        }
        return false;
    }

    private static boolean isProcessAlive(Process p) {
        try {
            p.exitValue();
            return false;
        } catch (IllegalThreadStateException running) {
            return true;
        }
    }

    static String findSuBinary() {
        String[] paths = {
                "/debug_ramdisk/su",
                "/product/bin/su",
                "/system/bin/su",
                "/system/xbin/su",
                "/sbin/su",
                "/system_ext/bin/su",
                "/vendor/bin/su",
                "/odm/bin/su",
                "/su/bin/su",
                "/data/adb/ksu/bin/su",
                "/data/adb/ap/bin/su"
        };
        for (String p : paths) {
            try {
                if (new File(p).exists()) return p;
            } catch (Throwable ignored) {}
        }
        String pathEnv = System.getenv("PATH");
        if (pathEnv != null) {
            for (String dir : pathEnv.split(":")) {
                if (dir == null || dir.isEmpty()) continue;
                try {
                    File f = new File(dir, "su");
                    if (f.exists()) return f.getAbsolutePath();
                } catch (Throwable ignored) {}
            }
        }
        // Fallback to PATH exec("su") for KernelSU / APatch where su is invisible to stat() until executed!
        return "su";
    }

    private List<String> sendCommand(String cmd) {
        if (pipeOut == null || pipeIn == null) return null;
        try {
            pipeOut.write((cmd + "\n").getBytes(StandardCharsets.US_ASCII));
            pipeOut.flush();
            return readUntilMarker(pipeIn);
        } catch (Throwable t) {
            closePipe();
            return null;
        }
    }

    private List<String> readUntilMarker(BufferedReader br) {
        List<String> lines = new ArrayList<>(96);
        try {
            String line;
            while ((line = br.readLine()) != null) {
                if (MARKER.equals(line)) return lines;
                lines.add(line);
                if (lines.size() > 600) break;
            }
        } catch (Throwable t) {
            return null;
        }
        return null;
    }

    public synchronized TelemetrySnapshot sample() {
        TelemetrySnapshot snap = new TelemetrySnapshot();
        snap.timestampMs = SystemClock.elapsedRealtime();

        // Always read universal Android BatteryManager + sticky broadcast first
        Intent intent = appCtx.registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
        int status = BatteryManager.BATTERY_STATUS_UNKNOWN;
        int healthCode = BatteryManager.BATTERY_HEALTH_GOOD;
        int plugged = 0;
        if (intent != null) {
            int level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1);
            int scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100);
            if (level >= 0 && scale > 0) snap.socPercent = (level * 100) / scale;
            int vMv = intent.getIntExtra(BatteryManager.EXTRA_VOLTAGE, 0);
            snap.vBatUv = vMv > 100000 ? vMv : vMv * 1000L;
            snap.tempDeciC = intent.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0);
            status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, BatteryManager.BATTERY_STATUS_UNKNOWN);
            plugged = intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0);
            snap.pluggedType = plugged;
            snap.plugged = (plugged != 0);
            snap.statusStr = mapStatus(status);
            healthCode = intent.getIntExtra(BatteryManager.EXTRA_HEALTH, BatteryManager.BATTERY_HEALTH_GOOD);
            snap.healthStr = mapHealth(healthCode);
            String tech = intent.getStringExtra(BatteryManager.EXTRA_TECHNOLOGY);
            if (tech != null && !tech.isEmpty()) snap.techStr = tech;

            // Hidden/standard negotiated max extras & Android 14-17 battery health extras
            int maxChgV = intent.getIntExtra("max_charging_voltage", 0);
            int maxChgI = intent.getIntExtra("max_charging_current", 0);
            if (maxChgV > 0) snap.vInMaxUv = maxChgV > 100000 ? maxChgV : maxChgV * 1000L;
            if (maxChgI > 0) snap.iInMaxUa = maxChgI > 50000 ? maxChgI : maxChgI * 1000L;
            // Android 14-17 Health HAL reports 0 when kernel fuel gauge has no cycle_count node; only accept > 0 here (sysfs still overrides).
            int cycExtra = intent.getIntExtra("android.os.extra.CYCLE_COUNT", -1);
            if (cycExtra > 0) snap.cycleCount = cycExtra;
            int maxCapUah = intent.getIntExtra("android.os.extra.MAXIMUM_CAPACITY", 0);
            int desCapUah = intent.getIntExtra("android.os.extra.DESIGN_CAPACITY", 0);
            if (maxCapUah > 100_000) snap.chargeFullUah = maxCapUah;
            if (desCapUah > 100_000) snap.chargeDesignUah = desCapUah;
        }

        if (batteryManager != null) {
            long curNow = batteryManager.getLongProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW);
            long curAvg = batteryManager.getLongProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_AVERAGE);
            long cc = batteryManager.getLongProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER);
            long validAvg = (curAvg != Long.MIN_VALUE && curAvg != Integer.MIN_VALUE) ? curAvg : 0L;
            if (curNow != Long.MIN_VALUE && curNow != Integer.MIN_VALUE) {
                snap.iBatUa = normalizeCurrentUa(curNow, validAvg, status, plugged, snap.socPercent, false, snap.vBatUv, snap.vOcvUv);
            }
            if (curAvg != Long.MIN_VALUE && curAvg != Integer.MIN_VALUE) {
                snap.iBatAvgUa = normalizeCurrentUa(curAvg, curAvg, status, plugged, snap.socPercent, false, snap.vBatUv, snap.vOcvUv);
            }
            if (cc > 0) snap.chargeCounterUah = cc;
        }

        // Strict privilege hierarchy: Root (UID 0) -> ADB (UID 2000) -> Shizuku (UID 2000) -> Direct ASM / Android API
        long rBatFgUohm = 0;
        Map<String, Map<String, String>> psyMap = null;
        Map<String, String> extraFields = new HashMap<>();

        if (AdbBridge.isReady() && AdbBridge.getUid() == 0) {
            snap.privilegeMode = TelemetrySnapshot.MODE_ROOT;
            sRootGranted = true;
            triggerAdbDiscoveryAsync();
            String liveRaw = AdbBridge.readLive();
            if (liveRaw != null && !liveRaw.isEmpty()) {
                psyMap = parsePowerSupplies(splitLines(liveRaw), extraFields);
            }
        } else if (ensureRootPipe()) {
            snap.privilegeMode = TelemetrySnapshot.MODE_ROOT;
            List<String> lines = sendCommand("R");
            if (lines != null && !lines.isEmpty()) {
                psyMap = parsePowerSupplies(lines, extraFields);
            }
            pollPipeThermal(extraFields);
        } else if (AdbBridge.isReady()) {
            snap.privilegeMode = TelemetrySnapshot.MODE_ADB;
            triggerAdbDiscoveryAsync();
            String liveRaw = AdbBridge.readLive();
            if (liveRaw != null && !liveRaw.isEmpty()) {
                psyMap = parsePowerSupplies(splitLines(liveRaw), extraFields);
            }
        } else if (ensureShizukuPipe()) {
            snap.privilegeMode = activeMode;
            List<String> lines = sendCommand("R");
            if (lines != null && !lines.isEmpty()) {
                psyMap = parsePowerSupplies(lines, extraFields);
            }
            pollPipeThermal(extraFields);
        }

        if (psyMap != null && !psyMap.isEmpty()) {
            rBatFgUohm = applySysfsMap(snap, psyMap, extraFields, status, healthCode);
        } else {
            // Tier 3: Try direct ASM syscalls to /sys/class/power_supply/ (works on permissive/older OEM ROMs!)
            rBatFgUohm = tryDirectAsmSysfs(snap, status);
            parseChipTemperatures(snap, null, extraFields);
            detectThrottling(snap, null, null, extraFields, status, healthCode);
        }

        // Universal Battery Health fallbacks (works even when SELinux blocks /sys/class/power_supply/battery)
        boolean designFromSysfs = snap.chargeDesignUah > 0;
        if (snap.chargeDesignUah <= 0) {
            long ppDesign = subsystemEstimator.getDesignCapacityUah();
            if (ppDesign > 0) snap.chargeDesignUah = ppDesign;
        }
        // On Samsung / OEMs where PowerProfile reports rated minimum (e.g. 3020 mAh) while kernel charge_full
        // reports typical spec (e.g. 3100 mAh), align design to typical so health never shows bogus >100%!
        if (!designFromSysfs && snap.chargeDesignUah > 0 && snap.chargeFullUah > snap.chargeDesignUah
                && snap.chargeFullUah <= (snap.chargeDesignUah * 108L) / 100L) {
            snap.chargeDesignUah = snap.chargeFullUah;
        }
        if (snap.chargeFullUah <= 0) {
            if (cachedLearnedFullUah > 0) {
                snap.chargeFullUah = cachedLearnedFullUah;
            } else if (snap.chargeCounterUah > 0 && snap.socPercent >= 15) {
                long estFull = (snap.chargeCounterUah * 100L) / snap.socPercent;
                boolean sane = (snap.chargeDesignUah <= 0)
                        || (estFull >= (snap.chargeDesignUah * 40L) / 100L
                            && estFull <= (snap.chargeDesignUah * 115L) / 100L);
                if (sane) {
                    if (snap.chargeDesignUah > 0 && estFull > snap.chargeDesignUah) estFull = snap.chargeDesignUah;
                    emaEstFullUah = (emaEstFullUah == 0) ? estFull : ((emaEstFullUah * 7L + estFull) / 8L);
                    snap.chargeFullUah = emaEstFullUah;
                }
            }
        }

        if (snap.cycleCount < 0 && cachedCycleCount >= 0) {
            snap.cycleCount = cachedCycleCount;
        }
        if (cachedAsocPct > 0 && cachedAsocPct <= 100 && snap.chargeDesignUah > 0
                && (snap.chargeFullUah <= 0 || snap.chargeFullUah == snap.chargeDesignUah)) {
            snap.chargeFullUah = (snap.chargeDesignUah * cachedAsocPct) / 100L;
        }

        // If still no live VBUS but plugged, fall back to safe nominal voltage (never a static 20V IC rating!)
        if (!snap.hasLiveVbus && snap.plugged) {
            if (snap.vInMaxUv >= 4_500_000L && snap.vInMaxUv <= 12_500_000L) snap.vInUv = snap.vInMaxUv;
            else snap.vInUv = 5_000_000L;
        }

        // Reset input resistance memory when unplugged or switching PD/QC voltage tier (e.g. 5V <-> 9V)
        if (!snap.plugged || (prevVInUv > 0 && snap.vInUv > 0 && Math.abs(snap.vInUv - prevVInUv) > 1_200_000L)) {
            prevVInUv = 0;
            prevIInUa = 0;
            prevRInMohm = 0;
        }

        // In variable-voltage PPS mode, vInMaxUv is the APDO ceiling (e.g. 11V), NOT open-circuit VBUS,
        // so pass 0 for vInMaxUv into ASM rIn drop fallback (only dynamic dV/dI is valid on PPS).
        boolean ppsMode = snap.activeProtocol.contains("PPS")
                || snap.protocolBadges.contains("Charge Directe (2:1)")
                || snap.protocolBadges.contains("Direct Charge (2:1)")
                || snap.protocolBadges.contains("PD PPS Actif")
                || snap.protocolBadges.contains("PD PPS Active");

        // Invoke Pure-Assembly Fixed-Point Physics Engine!
        asmIn[0] = snap.vInUv;
        asmIn[1] = Math.max(0L, snap.iInUa);
        asmIn[2] = ppsMode ? 0L : snap.vInMaxUv;
        asmIn[3] = snap.vChgUv;
        asmIn[4] = Math.max(0L, snap.iChgUa);
        asmIn[5] = snap.vBatUv;
        asmIn[6] = snap.iBatUa;
        asmIn[7] = snap.vOcvUv;
        asmIn[8] = rBatFgUohm;
        asmIn[9] = prevVInUv;
        asmIn[10] = prevIInUa;
        asmIn[11] = prevRInMohm;
        asmIn[12] = prevVBatUv;
        asmIn[13] = prevIBatUa;
        asmIn[14] = prevRBatMohm;
        asmIn[15] = (snap.plugged ? 1L : 0L) | (snap.hasLiveVbus ? 2L : 0L);

        NativeCore.computeTelemetry(asmIn, asmOut);

        snap.pInMw = asmOut[0];
        snap.pChgMw = asmOut[1];
        snap.pBatMw = asmOut[2];
        snap.pSysMw = asmOut[3];
        snap.pBatOutMw = asmOut[4];
        snap.pLossMw = asmOut[5];
        snap.effPmicPermille = asmOut[6];
        snap.effGlobalPermille = asmOut[7];
        snap.rInMohm = asmOut[8];
        snap.rInMethod = (int) asmOut[9];
        snap.rBatMohm = asmOut[10];
        snap.rBatMethod = (int) asmOut[11];
        snap.pSysEstimated = snap.plugged && !snap.hasBuckOutput && snap.pInMw > 0;

        // Parse real hardware backlight brightness (0..100%) and GPU frequency/load
        int hwBlPct = parseBacklightPct(extraFields);
        parseGpuMetrics(snap, extraFields);
        if (snap.gpuCurMhz <= 0) {
            int directGpu = SubsystemEstimator.readDirectGpuMhz();
            if (directGpu > 0) snap.gpuCurMhz = directGpu;
        }
        if (snap.gpuLoadPct < 0) {
            int directBusy = SubsystemEstimator.readDirectKgslBusyPct();
            if (directBusy >= 0) {
                snap.gpuLoadPct = directBusy;
                snap.gpuLoadEstimated = false;
            }
        }
        if (Float.isNaN(snap.tempGpuC)) {
            float directGpuT = SubsystemEstimator.readDirectGpuTempC();
            if (!Float.isNaN(directGpuT)) snap.tempGpuC = directGpuT;
        }

        // Parse reverse wireless charging (Qi TX / Battery Share / PowerShare) state BEFORE subsystem scaling
        // so wireless TX power never inflates the phone's own system power consumption!
        detectReverseWireless(snap, psyMap, extraFields);

        // Live Subsystem Estimation + Physics-Consistent Power Reconciliation!
        // Only trust ASM's snap.pSysMw directly for scaling when unplugged (and NOT reverse-Qi TX!) or when a verified buck-output sensor exists.
        boolean isUnpluggedDischarging = !snap.plugged && !snap.rtxActive && snap.pBatOutMw > 0;
        long knownSysMw = (!snap.plugged && !snap.rtxActive) || (snap.plugged && snap.hasBuckOutput) ? snap.pSysMw : 0L;
        String cpuStat = extraFields != null ? extraFields.get("CPU_STAT") : null;
        snap.subsystems = subsystemEstimator.estimate(snap.vBatUv, knownSysMw, isUnpluggedDischarging, hwBlPct, cpuStat);
        long modelSysMw = snap.subsystems != null ? snap.subsystems.totalMw : 0L;
        if (snap.subsystems != null) {
            snap.cpuCurMhz = snap.subsystems.cpuCurMhz;
            snap.brightnessMeasured = snap.subsystems.brightnessMeasured;
            snap.cpuLoadMeasured = snap.subsystems.cpuLoadMeasured;
            int cl = snap.subsystems.cpuLoadPct;
            // Synchronous DVFS CPU Buck DC-DC efficiency curve (~84% at light PFM load, ~91% mid-load peak, ~88% heavy I²R load)
            snap.cpuBuckEffPct = (cl < 15) ? 85 : (cl < 35 ? 89 : (cl <= 75 ? 91 : 88));
        }

        // Nominal PMIC conversion efficiency by charger topology:
        // - 2:1 Direct Charge Pump (USB-PD PPS, e.g. PCA9468): ~96%
        // - High-Voltage Buck (9V/12V/15V/20V PD / QC): ~90%
        // - Standard 5V Buck: ~91%
        boolean isDirectPps = snap.activeProtocol.contains("PPS")
                || snap.protocolBadges.contains("Charge Directe (2:1)")
                || snap.protocolBadges.contains("Direct Charge (2:1)")
                || snap.protocolBadges.contains("PD PPS Actif")
                || snap.protocolBadges.contains("PD PPS Active");
        long nomEffPct = isDirectPps ? 96L : (snap.vInUv >= 7_500_000L ? 90L : 91L);

        if (snap.plugged && snap.pInMw <= 50L && snap.pBatOutMw < 150L) {
            long pSys = Math.max(250L, modelSysMw);
            long effPct = (snap.vInUv >= 7_500_000L || snap.vInMaxUv >= 8_500_000L) ? 90L : 89L;
            applyReconstructedPower(snap, Math.max(0L, snap.pBatMw) + pSys, pSys, effPct, true);
        } else if (snap.plugged && snap.pBatMw > 250L && snap.pInMw < snap.pBatMw + 150L) {
            long pSys = Math.max(250L, modelSysMw);
            applyReconstructedPower(snap, snap.pBatMw + pSys, pSys, nomEffPct, false);
        } else if (snap.plugged && !snap.hasBuckOutput && snap.pInMw > 100L) {
            long maxPlausibleSysMw = Math.max(5_000L, modelSysMw * 3L + 2_000L);
            long pBatPos = Math.max(0L, snap.pBatMw);
            long rawSysImplied = (snap.pInMw * nomEffPct + 50L) / 100L - pBatPos;
            if (rawSysImplied > maxPlausibleSysMw && snap.vInUv > snap.vBatUv + 1_200_000L && snap.vBatUv > 2_500_000L) {
                long pOutIfBatSide = (snap.vBatUv / 1000L) * (snap.iInUa / 1000L) / 1000L;
                long pSysIfBatSide = pOutIfBatSide - pBatPos;
                if (pOutIfBatSide >= pBatPos + 150L && pSysIfBatSide <= maxPlausibleSysMw) {
                    applyReconstructedPower(snap, pOutIfBatSide, Math.max(0L, pSysIfBatSide), nomEffPct, false);
                } else {
                    long pSys = Math.max(250L, modelSysMw);
                    applyReconstructedPower(snap, pBatPos + pSys, pSys, nomEffPct, false);
                }
            } else {
                long pBuckNom = (snap.pInMw * nomEffPct + 50L) / 100L;
                long pSysFromIn = pBuckNom - snap.pBatMw;
                long minRealisticSys = Math.max(150L, (modelSysMw * 30L) / 100L);
                if (snap.pBatMw <= 0 || pSysFromIn >= minRealisticSys) {
                    snap.pChgMw = pBuckNom;
                    snap.pSysMw = Math.max(0L, pSysFromIn);
                    snap.pLossMw = Math.max(0L, snap.pInMw - pBuckNom);
                    snap.effPmicPermille = nomEffPct * 10L;
                    snap.pSysEstimated = true;
                } else {
                    long maxEffPct = isDirectPps ? 97L : 93L;
                    long pBuckAdj = Math.min((snap.pInMw * maxEffPct) / 100L, snap.pBatMw + Math.max(250L, modelSysMw));
                    if (pBuckAdj > snap.pBatMw) {
                        snap.pChgMw = pBuckAdj;
                        snap.pSysMw = pBuckAdj - snap.pBatMw;
                        snap.pLossMw = Math.max(0L, snap.pInMw - pBuckAdj);
                        snap.effPmicPermille = Math.min(maxEffPct * 10L, (pBuckAdj * 1000L + snap.pInMw / 2L) / snap.pInMw);
                        snap.pSysEstimated = true;
                    }
                }
            }
            if (snap.pSysMw > 0) {
                snap.subsystems = subsystemEstimator.estimate(snap.vBatUv, snap.pSysMw, false, hwBlPct, cpuStat);
                if (snap.subsystems != null) {
                    snap.cpuCurMhz = snap.subsystems.cpuCurMhz;
                    snap.brightnessMeasured = snap.subsystems.brightnessMeasured;
                    snap.cpuLoadMeasured = snap.subsystems.cpuLoadMeasured;
                }
            }
        }

        // Reconcile Reverse Wireless Charging (Qi TX / Battery Share / PowerShare) power split
        if (snap.rtxActive) {
            reconcileReverseWireless(snap, modelSysMw, hwBlPct, cpuStat);
        }

        // Physical per-converter loss split when 2:1 Direct Charge Pump (PPS) runs in parallel with NVDC Buck:
        // - 2:1 Charge Pump carries P_bat at ~97% efficiency (loss ≈ 3.1% of P_bat)
        // - NVDC PMIC Buck ONLY carries P_sys (V_SYS rail) at ~90% efficiency (loss ≈ 11.1% of P_sys)
        // Total pLossBuckMw + pLossPumpMw == pLossMw so the PMIC Buck never displays the whole 20W+ pump loss!
        if (snap.plugged && isDirectPps && snap.pBatMw > 200L) {
            long pSysPos = Math.max(0L, snap.pSysMw);
            long pBatPos = snap.pBatMw;
            long buckNomLoss = pSysPos > 20L ? Math.max(10L, (pSysPos * 111L) / 1000L) : 0L;
            long pumpNomLoss = Math.max(20L, (pBatPos * 31L) / 1000L);
            long totLoss = Math.max(0L, snap.pLossMw);
            long sumNom = buckNomLoss + pumpNomLoss;
            if (totLoss > 0L && sumNom > 0L) {
                snap.pLossBuckMw = (totLoss * buckNomLoss + sumNom / 2L) / sumNom;
                snap.pLossPumpMw = Math.max(0L, totLoss - snap.pLossBuckMw);
            } else {
                snap.pLossBuckMw = buckNomLoss;
                snap.pLossPumpMw = pumpNomLoss;
            }
            snap.effBuckPermille = (pSysPos > 20L)
                    ? Math.max(700L, Math.min(960L, (pSysPos * 1000L) / (pSysPos + snap.pLossBuckMw)))
                    : 900L;
            snap.effPumpPermille = (pBatPos > 50L)
                    ? Math.max(910L, Math.min(990L, (pBatPos * 1000L) / (pBatPos + snap.pLossPumpMw)))
                    : 970L;
        } else {
            snap.pLossBuckMw = snap.pLossMw;
            snap.effBuckPermille = snap.effPmicPermille;
            snap.pLossPumpMw = -1L;
            snap.effPumpPermille = -1L;
        }

        // Compute NVDC System Rail Voltage (V_SYS):
        // - Unplugged (BATT-FET closed, Rds~20mOhm): V_SYS ≈ V_BAT directly
        // - Plugged (NVDC Buck): V_SYS ≈ max(3.60V, V_BAT + 50mV) (or V_BAT + 80mV on 2S dual-cell)
        if (snap.vSysUv <= 0 && snap.vBatUv > 0) {
            if (!snap.plugged) {
                snap.vSysUv = snap.vBatUv;
                snap.vSysMeasured = true;
            } else {
                boolean is2S = snap.vBatUv > 6_000_000L;
                snap.vSysUv = is2S ? (snap.vBatUv + 80_000L) : Math.max(3_600_000L, snap.vBatUv + 50_000L);
                snap.vSysMeasured = false;
            }
        }

        // Persist ultra-compact 24-byte ring-buffer history (1-min aggregated, <= 240 KB max!)
        historyStore.recordTick(snap);

        // Update EMA & previous sample state (only with real hardware VBUS current, not reconstructed bypass)
        if (snap.hasLiveVbus && !snap.pInEstimated && snap.vInUv > 0 && snap.iInUa > 0) {
            prevVInUv = snap.vInUv;
            prevIInUa = snap.iInUa;
            if (snap.rInMethod == 1 && snap.rInMohm > 0) prevRInMohm = snap.rInMohm;
        }
        if (snap.vBatUv > 0) {
            prevVBatUv = snap.vBatUv;
            prevIBatUa = snap.iBatUa;
            if (snap.rBatMethod == 3 && snap.rBatMohm > 0) prevRBatMohm = snap.rBatMohm;
        }

        // Charging rate (%/h) and ETA
        computeChargeRateAndEta(snap);

        // Fallback protocols if sysfs didn't populate them
        if (snap.protocolBadges.isEmpty()) {
            populateFallbackProtocols(snap);
        }
        // Surface Reverse Wireless Charging (Qi TX) in protocol header / badges
        if (snap.rtxActive) {
            String txLabel = I18n.t("Qi Inversé (TX)", "Reverse Qi (TX)");
            if (!snap.plugged) {
                snap.activeProtocol = txLabel;
                snap.protocolBadges.clear();
                addUnique(snap.protocolBadges, I18n.t("Partage batterie", "Battery Share"));
                if (snap.rtxTransferring && snap.pRtxMw > 0) {
                    addUnique(snap.protocolBadges, "TX " + (snap.rtxMeasured ? "" : "~") + Fmt.w2(snap.pRtxMw));
                } else {
                    addUnique(snap.protocolBadges, I18n.t("TX prêt (attente)", "TX ready (standby)"));
                }
            } else {
                addUnique(snap.protocolBadges, snap.rtxTransferring && snap.pRtxMw > 0
                        ? ("Qi TX " + (snap.rtxMeasured ? "" : "~") + Fmt.w1(snap.pRtxMw))
                        : txLabel);
            }
        }

        // If no live VBUS and power clearly exceeds 5V/2A (10W) on AC, refine nominal HV VBUS (~9V) for realistic current
        if (!snap.hasLiveVbus && snap.plugged && snap.vInMaxUv <= 0
                && (snap.pluggedType & BatteryManager.BATTERY_PLUGGED_AC) != 0
                && (snap.pInMw >= 11_000L || snap.pBatMw >= 9_500L)) {
            snap.vInUv = 9_000_000L;
            if (snap.pInMw > 0) {
                snap.iInUa = (snap.pInMw * 1_000_000L) / (snap.vInUv / 1000L);
            }
        }

        // Attach discovered chips (and update battery summary chip)
        snap.chips.addAll(cachedChips);
        if (snap.pdRevision.isEmpty()) snap.pdRevision = cachedPdRevision;
        if (snap.pdProfiles.isEmpty()) snap.pdProfiles.addAll(cachedPdProfiles);

        return snap;
    }

    private long tryDirectAsmSysfs(TelemetrySnapshot snap, int status) {
        boolean anyRead = false;
        long rBatFg = 0;

        boolean wlc = (snap.pluggedType & BatteryManager.BATTERY_PLUGGED_WIRELESS) != 0;
        String[] usbBases = wlc
                ? new String[]{"/sys/class/power_supply/wireless/", "/sys/class/power_supply/wlc/", "/sys/class/power_supply/dc/"}
                : new String[]{"/sys/class/power_supply/usb/", "/sys/class/power_supply/ac/", "/sys/class/power_supply/dc/"};
        for (String base : usbBases) {
            long online = NativeCore.readSysfsLong(base + "online");
            if (online == 1) {
                anyRead = true;
                long v = NativeCore.readSysfsLong(base + "voltage_now");
                long i = NativeCore.readSysfsLong(base + "current_now");
                long vmax = NativeCore.readSysfsLong(base + "voltage_max");
                long imax = NativeCore.readSysfsLong(base + "current_max");
                long ilim = NativeCore.readSysfsLong(base + "input_current_limit");
                if (v != NativeCore.SYSFS_ERR && v > 0) {
                    snap.vInUv = normalizeVoltageUv(v);
                    snap.hasLiveVbus = true;
                }
                if (i != NativeCore.SYSFS_ERR && i >= 0) {
                    snap.iInUa = normalizeUnsignedCurrentUa(i);
                    snap.hasLiveInputCurrent = true;
                }
                if (vmax != NativeCore.SYSFS_ERR && vmax > 0) snap.vInMaxUv = normalizeVoltageUv(vmax);
                if (imax != NativeCore.SYSFS_ERR && imax > 0) snap.iInMaxUa = normalizeUnsignedCurrentUa(imax);
                if (ilim != NativeCore.SYSFS_ERR && ilim > 0) snap.iInputLimitUa = normalizeUnsignedCurrentUa(ilim);
                break;
            }
        }

        long fgR = NativeCore.readSysfsLong("/sys/class/power_supply/battery/resistance");
        if (fgR != NativeCore.SYSFS_ERR && fgR > 0) {
            rBatFg = fgR;
            anyRead = true;
        }
        long ocv = NativeCore.readSysfsLong("/sys/class/power_supply/battery/voltage_ocv");
        if (ocv == NativeCore.SYSFS_ERR || ocv <= 0) {
            ocv = NativeCore.readSysfsLong("/sys/class/power_supply/battery/batt_inbat_voltage_ocv");
        }
        if (ocv != NativeCore.SYSFS_ERR && ocv > 0) {
            snap.vOcvUv = normalizeVoltageUv(ocv);
            anyRead = true;
        }
        long cfull = NativeCore.readSysfsLong("/sys/class/power_supply/battery/charge_full");
        if (cfull != NativeCore.SYSFS_ERR && cfull > 0) {
            snap.chargeFullUah = cfull;
            anyRead = true;
        }
        long cdes = NativeCore.readSysfsLong("/sys/class/power_supply/battery/charge_full_design");
        if (cdes != NativeCore.SYSFS_ERR && cdes > 0) snap.chargeDesignUah = cdes;

        long cyc = NativeCore.readSysfsLong("/sys/class/power_supply/battery/cycle_count");
        if (cyc == NativeCore.SYSFS_ERR || cyc <= 0) cyc = NativeCore.readSysfsLong("/sys/class/power_supply/battery/battery_cycle");
        if (cyc == NativeCore.SYSFS_ERR || cyc <= 0) cyc = NativeCore.readSysfsLong("/sys/class/power_supply/battery/batt_cycle");
        if (cyc == NativeCore.SYSFS_ERR || cyc <= 0) cyc = NativeCore.readSysfsLong("/sys/class/power_supply/battery/fg_cycle");
        if (cyc != NativeCore.SYSFS_ERR && cyc > 0) {
            snap.cycleCount = (int) cyc;
            anyRead = true;
        }
        long chgT = NativeCore.readSysfsLong("/sys/class/power_supply/battery/chg_temp");
        if (chgT != NativeCore.SYSFS_ERR && chgT > 50 && chgT < 1200) {
            snap.tempPmicC = chgT / 10f;
            anyRead = true;
        }
        long secApT = NativeCore.readSysfsLong("/sys/devices/virtual/sec/sec-ap-thermistor/temperature");
        if (secApT != NativeCore.SYSFS_ERR && secApT > 50 && secApT < 1200) {
            snap.tempCpuC = secApT / 10f;
        }
        long uaNow = NativeCore.readSysfsLong("/sys/class/power_supply/battery/batt_current_ua_now");
        long uaAvg = NativeCore.readSysfsLong("/sys/class/power_supply/battery/batt_current_ua_avg");
        if (uaNow != NativeCore.SYSFS_ERR && Math.abs(uaNow) >= 1_000L) {
            batteryUsesMicroAmps = true;
            long vAvg = (uaAvg != NativeCore.SYSFS_ERR) ? uaAvg : 0L;
            snap.iBatUa = normalizeCurrentUa(uaNow, vAvg, status, snap.pluggedType, snap.socPercent, true, snap.vBatUv, snap.vOcvUv);
            if (uaAvg != NativeCore.SYSFS_ERR) {
                snap.iBatAvgUa = normalizeCurrentUa(uaAvg, uaAvg, status, snap.pluggedType, snap.socPercent, true, snap.vBatUv, snap.vOcvUv);
            }
            anyRead = true;
        }

        if (anyRead) {
            snap.privilegeMode = TelemetrySnapshot.MODE_SYSFS_DIRECT;
        }
        return rBatFg;
    }

    private Map<String, Map<String, String>> parsePowerSupplies(List<String> lines, Map<String, String> extra) {
        Map<String, Map<String, String>> result = new LinkedHashMap<>();
        Map<String, String> current = null;
        for (String line : lines) {
            if (line.startsWith("@PSY:")) {
                String name = line.substring(5).trim();
                current = new HashMap<>();
                result.put(name, current);
            } else if (line.startsWith("@BAT_") || line.startsWith("@USB_") || line.startsWith("@THERM_")
                    || line.startsWith("@BL") || line.startsWith("@GPU") || line.startsWith("@CPU_")
                    || line.startsWith("@WLC_")) {
                int idx = line.indexOf(':');
                if (idx > 0) extra.put(line.substring(1, idx), line.substring(idx + 1).trim());
            } else if (current != null) {
                int eq = line.indexOf('=');
                if (eq > 0) {
                    current.put(line.substring(0, eq).trim(), line.substring(eq + 1).trim());
                }
            }
        }
        return result;
    }

    private void triggerAdbDiscoveryAsync() {
        if (!discoveryDone && !discoveryInFlight) {
            discoveryInFlight = true;
            Thread dt = new Thread(() -> {
                try {
                    String dRaw = AdbBridge.discover();
                    if (dRaw != null && !dRaw.isEmpty()) {
                        synchronized (PowerCollector.this) {
                            parseDiscovery(splitLines(dRaw));
                            discoveryDone = true;
                        }
                    }
                } finally {
                    discoveryInFlight = false;
                }
            }, "reborne-disc");
            dt.setDaemon(true);
            dt.start();
        }
    }

    private void pollPipeThermal(Map<String, String> extraFields) {
        long now = SystemClock.elapsedRealtime();
        if (now - lastPipeThermMs >= 3_000L) {
            lastPipeThermMs = now;
            List<String> tl = sendCommand("T");
            if (tl != null) {
                cachedPipeTherm.clear();
                for (String line : tl) {
                    if (line.startsWith("@THERM_") || line.startsWith("@BL_") || line.startsWith("@WLC_")) {
                        int idx = line.indexOf(':');
                        if (idx > 0) cachedPipeTherm.put(line.substring(1, idx), line.substring(idx + 1).trim());
                    }
                }
            }
        }
        extraFields.putAll(cachedPipeTherm);
    }

    private long applySysfsMap(TelemetrySnapshot snap, Map<String, Map<String, String>> psyMap,
                               Map<String, String> extra, int androidStatus, int healthCode) {
        long rBatFgUohm = 0;

        // 1. Battery & Fuel Gauge
        Map<String, String> bat = psyMap.get("battery");
        Map<String, String> fg = firstPresent(psyMap, "maxfg", "bms", "fg", "sc27xx-fgu", "max1720x", "qcom_fg", "mtk_gauge");
        Map<String, String> batSrc = bat != null ? bat : fg;

        if (batSrc != null) {
            long v = parseLong(batSrc.get("POWER_SUPPLY_VOLTAGE_NOW"), 0);
            if (v > 0) snap.vBatUv = normalizeVoltageUv(v);
            long ocv = parseLong(batSrc.get("POWER_SUPPLY_VOLTAGE_OCV"), 0);
            if (ocv <= 0 && fg != null) ocv = parseLong(fg.get("POWER_SUPPLY_VOLTAGE_OCV"), 0);
            if (ocv <= 0) ocv = parseLong(extra.get("BAT_batt_inbat_voltage_ocv"), 0);
            if (ocv > 0) snap.vOcvUv = normalizeVoltageUv(ocv);

            String stStr = batSrc.get("POWER_SUPPLY_STATUS");
            if (stStr != null && !stStr.isEmpty()) {
                snap.statusStr = translateStatus(stStr);
            }
            int effStatus = androidStatus;
            if ("Charging".equalsIgnoreCase(stStr)) effStatus = BatteryManager.BATTERY_STATUS_CHARGING;
            else if ("Discharging".equalsIgnoreCase(stStr)) effStatus = BatteryManager.BATTERY_STATUS_DISCHARGING;
            else if ("Full".equalsIgnoreCase(stStr)) effStatus = BatteryManager.BATTERY_STATUS_FULL;

            long iNow = parseLong(extra.get("BAT_batt_current_ua_now"), Long.MIN_VALUE);
            long iAvg = parseLong(extra.get("BAT_batt_current_ua_avg"), Long.MIN_VALUE);
            if (iNow != Long.MIN_VALUE) {
                batteryUsesMicroAmps = true;
            } else {
                iNow = parseLong(batSrc.get("POWER_SUPPLY_CURRENT_NOW"), Long.MIN_VALUE);
                iAvg = parseLong(batSrc.get("POWER_SUPPLY_CURRENT_AVG"), Long.MIN_VALUE);
            }
            long cap = parseLong(batSrc.get("POWER_SUPPLY_CAPACITY"), -1);
            if (cap >= 0 && cap <= 100) snap.socPercent = (int) cap;
            long validAvg = (iAvg != Long.MIN_VALUE) ? iAvg : 0L;
            if (iNow != Long.MIN_VALUE) {
                snap.iBatUa = normalizeCurrentUa(iNow, validAvg, effStatus, snap.pluggedType, snap.socPercent, true, snap.vBatUv, snap.vOcvUv);
            }
            if (iAvg != Long.MIN_VALUE) {
                snap.iBatAvgUa = normalizeCurrentUa(iAvg, iAvg, effStatus, snap.pluggedType, snap.socPercent, true, snap.vBatUv, snap.vOcvUv);
            }
            long temp = parseLong(batSrc.get("POWER_SUPPLY_TEMP"), Long.MIN_VALUE);
            if (temp != Long.MIN_VALUE) snap.tempDeciC = (int) temp;
            long cc = parseLong(batSrc.get("POWER_SUPPLY_CHARGE_COUNTER"), 0);
            if (cc > 0) snap.chargeCounterUah = cc;
            long cf = parseLong(batSrc.get("POWER_SUPPLY_CHARGE_FULL"), 0);
            if (cf > 0) snap.chargeFullUah = cf;
            long cfd = parseLong(batSrc.get("POWER_SUPPLY_CHARGE_FULL_DESIGN"), 0);
            if (cfd > 0) snap.chargeDesignUah = cfd;
            long cyc = parseLong(batSrc.get("POWER_SUPPLY_CYCLE_COUNT"), -1);
            if (cyc <= 0) cyc = parseLong(extra.get("BAT_battery_cycle"), -1);
            if (cyc > 0) snap.cycleCount = (int) cyc;
            String tech = batSrc.get("POWER_SUPPLY_TECHNOLOGY");
            if (tech != null && !tech.isEmpty()) snap.techStr = tech;
        }

        // Fuel gauge resistance
        long rInst = parseLong(extra.get("BAT_resistance"), 0);
        long rAvg = parseLong(extra.get("BAT_resistance_avg"), 0);
        if (rInst > 0) rBatFgUohm = rInst;
        else if (rAvg > 0) rBatFgUohm = rAvg;

        // 2. Active Input Source (USB / Wireless / Direct Charge / AC)
        // Determine wireless charging FIRST so Qi EPP (which uses dc/WCIN and sometimes 2:1 pump) NEVER gets misclassified as USB!
        Map<String, String> usbPsy = psyMap.get("usb");
        Map<String, String> dcPsy = psyMap.get("dc");
        Map<String, String> wlcPsy = firstPresent(psyMap, "wireless", "wlc");
        boolean usbOnline = usbPsy != null && "1".equals(usbPsy.get("POWER_SUPPLY_ONLINE"));
        boolean dcOnline = dcPsy != null && "1".equals(dcPsy.get("POWER_SUPPLY_ONLINE"));
        boolean wlcOnline = wlcPsy != null && "1".equals(wlcPsy.get("POWER_SUPPLY_ONLINE"));
        String batDetailsRaw = extra.get("BAT_charge_details");
        boolean detailsWireless = batDetailsRaw != null && (batDetailsRaw.contains("WLC") || batDetailsRaw.contains("WIRELESS"));
        boolean wiredBit = (snap.pluggedType & (BatteryManager.BATTERY_PLUGGED_AC | BatteryManager.BATTERY_PLUGGED_USB)) != 0;
        boolean wirelessBit = (snap.pluggedType & BatteryManager.BATTERY_PLUGGED_WIRELESS) != 0;
        boolean isWireless = (wirelessBit && !wiredBit)
                || (!usbOnline && (wlcOnline || dcOnline || detailsWireless));
        if (isWireless && snap.pluggedType == 0) snap.pluggedType = BatteryManager.BATTERY_PLUGGED_WIRELESS;

        Map<String, String> activeInput = null;
        String activeInputName = "";
        String[] inputOrder = isWireless
                ? new String[]{"wireless", "wlc", "dc"}
                : new String[]{"usb", "pca9468-mains", "ac", "sgm4154x_charger", "mains", "pc_port", "dc", "wireless", "wlc"};
        for (String name : inputOrder) {
            Map<String, String> m = psyMap.get(name);
            if (m != null && "1".equals(m.get("POWER_SUPPLY_ONLINE"))) {
                long v = parseLong(m.get("POWER_SUPPLY_VOLTAGE_NOW"), 0);
                if (activeInput == null || v > 0) {
                    activeInput = m;
                    activeInputName = name;
                    if (v > 0) break;
                }
            }
        }
        // Fallback: scan any psy with matching type and ONLINE=1
        if (activeInput == null) {
            for (Map.Entry<String, Map<String, String>> e : psyMap.entrySet()) {
                Map<String, String> m = e.getValue();
                String t = m.get("POWER_SUPPLY_TYPE");
                if (!"1".equals(m.get("POWER_SUPPLY_ONLINE")) || t == null) continue;
                if (isWireless) {
                    if (t.equalsIgnoreCase("Wireless") || "dc".equals(e.getKey())) {
                        activeInput = m;
                        activeInputName = e.getKey();
                        break;
                    }
                } else if (t.contains("USB") || t.equalsIgnoreCase("Mains") || t.equalsIgnoreCase("Wireless")) {
                    activeInput = m;
                    activeInputName = e.getKey();
                    break;
                }
            }
        }

        // Fallback 2: cable/pad present (e.g. 100% full / Not charging / paused) with ONLINE=0 but PRESENT=1
        if (activeInput == null) {
            for (String name : inputOrder) {
                Map<String, String> m = psyMap.get(name);
                if (m != null && "1".equals(m.get("POWER_SUPPLY_PRESENT"))) {
                    activeInput = m;
                    activeInputName = name;
                    break;
                }
            }
        }

        if (activeInput != null) {
            boolean isOnline = "1".equals(activeInput.get("POWER_SUPPLY_ONLINE"));
            if (isOnline) snap.plugged = true;
            long vIn = parseLong(activeInput.get("POWER_SUPPLY_VOLTAGE_NOW"), 0);
            String rawIIn = activeInput.get("POWER_SUPPLY_CURRENT_NOW");
            if (rawIIn == null) rawIIn = activeInput.get("POWER_SUPPLY_INPUT_CURRENT_NOW");
            long iIn = parseLong(rawIIn, -1);
            long vMax = parseLong(activeInput.get("POWER_SUPPLY_VOLTAGE_MAX"), 0);
            long iMax = parseLong(activeInput.get("POWER_SUPPLY_CURRENT_MAX"), 0);
            long iLim = parseLong(activeInput.get("POWER_SUPPLY_INPUT_CURRENT_LIMIT"), 0);

            if (vIn > 0) {
                snap.vInUv = normalizeVoltageUv(vIn);
                snap.hasLiveVbus = true;
            }
            if (rawIIn != null && iIn >= 0) {
                snap.hasLiveInputCurrent = true;
                snap.iInUa = normalizeUnsignedCurrentUa(iIn);
            }
            if (vMax > 0) snap.vInMaxUv = normalizeVoltageUv(vMax);
            if (iMax > 0) snap.iInMaxUa = normalizeUnsignedCurrentUa(iMax);
            if (iLim > 0) snap.iInputLimitUa = normalizeUnsignedCurrentUa(iLim);

            // Universal live VBUS fallback: on Unisoc/MTK/Samsung when AC/charger is online (fast charge!),
            // the live VBUS ADC often still lives on `usb/voltage_now` even while `usb/online == 0`!
            if (!snap.hasLiveVbus && snap.plugged && !isWireless) {
                String[] vbusNodes = {"usb", "ac", "mains", "charger", "main-charger", "sgm4154x_charger", "sc27xx-charger", "dc"};
                for (String vn : vbusNodes) {
                    Map<String, String> vm = psyMap.get(vn);
                    if (vm == null) continue;
                    long vv = normalizeVoltageUv(parseLong(vm.get("POWER_SUPPLY_VOLTAGE_NOW"), 0));
                    if (vv >= 3_500_000L && vv <= 22_000_000L) {
                        snap.vInUv = vv;
                        snap.hasLiveVbus = true;
                        break;
                    }
                }
            }

            // Detect true hardware AICL clamping:
            // Must have input_current_limit < current_max AND actual input current pressed against the limit
            // (>= 82% of iInputLimitUa — e.g., drawing 777mA on a 2000mA limit is NOT being throttled!)
            // AND real VBUS drop (>= 200mV below nominal).
            boolean aiclActuallyPinned = snap.hasLiveInputCurrent
                    && snap.iInUa >= (snap.iInputLimitUa * 82L) / 100L
                    && snap.iInUa <= snap.iInputLimitUa + 150_000L;
            boolean vbusHasDrop = snap.hasLiveVbus && snap.vInMaxUv > 0 && snap.vInUv <= snap.vInMaxUv - 200_000L;
            if (isOnline && snap.iInputLimitUa > 0 && snap.iInMaxUa > 0
                    && snap.iInputLimitUa < snap.iInMaxUa - 100_000L && aiclActuallyPinned && vbusHasDrop) {
                snap.aiclActive = true;
            }
        }

        // 3. Universal Direct Charge Pump (2:1 / 4:1 PPS/VOOC across Pixel, Qualcomm, Xiaomi, Samsung, MTK, OnePlus) + Buck Output Stage
        Map<String, String> ppsActive = psyMap.get("gcpm_pps");
        boolean ppsOnline = ppsActive != null && "1".equals(ppsActive.get("POWER_SUPPLY_ONLINE"));
        List<Map<String, String>> activePumps = new ArrayList<>();
        for (Map.Entry<String, Map<String, String>> e : psyMap.entrySet()) {
            if ("1".equals(e.getValue().get("POWER_SUPPLY_ONLINE")) && isPumpPsy(e.getKey())) {
                activePumps.add(e.getValue());
            }
        }
        boolean directPumpOn = ppsOnline || !activePumps.isEmpty();

        // When a Direct Charge Pump is active, usb/current_now on many PMICs (Pixel max77759, QCOM SMB, etc.)
        // only measures the auxiliary system-buck path while bulk charging current flows through the charge pump(s)!
        if (directPumpOn && snap.plugged) {
            if (ppsOnline) {
                long vPps = normalizeVoltageUv(parseLong(ppsActive.get("POWER_SUPPLY_VOLTAGE_NOW"), 0));
                if (vPps > 5_500_000L && (!snap.hasLiveVbus || snap.vInUv < 5_500_000L)) {
                    snap.vInUv = vPps;
                    snap.hasLiveVbus = true;
                }
            }
            for (Map<String, String> pm : activePumps) {
                long vP = normalizeVoltageUv(parseLong(pm.get("POWER_SUPPLY_VOLTAGE_NOW"), 0));
                if (vP > 5_500_000L && (!snap.hasLiveVbus || snap.vInUv < 5_500_000L)) {
                    snap.vInUv = vP;
                    snap.hasLiveVbus = true;
                }
            }
            long pBatRawMw = snap.iBatUa > 0 ? ((snap.vBatUv / 1000L) * (snap.iBatUa / 1000L) / 1000L) : 0L;
            long vBus = snap.vInUv;
            if (pBatRawMw > 500L && vBus > 4_000_000L) {
                // Evaluate candidate input currents without EVER double-counting or confusing I_out (at V_bat) with I_in (at V_bus)!
                long targetInUa = ((pBatRawMw + 1_300L) * 1_045_000_000L) / vBus; // ~ (P_bat + 1.3W) / 0.957 / V_bus
                long minValidUa = (pBatRawMw * 1_010_000_000L) / vBus;
                long iUsb = snap.iInUa;
                long iPps = ppsOnline ? normalizeUnsignedCurrentUa(parseLong(ppsActive.get("POWER_SUPPLY_CURRENT_NOW"), 0)) : 0L;
                long sumPumpIn = 0L;
                long sumPumpOutToIn = 0L;
                for (Map<String, String> pm : activePumps) {
                    String rawC = pm.get("POWER_SUPPLY_CURRENT_NOW");
                    if (rawC == null) rawC = pm.get("POWER_SUPPLY_INPUT_CURRENT_NOW");
                    long c = normalizeUnsignedCurrentUa(parseLong(rawC, 0));
                    if (c < 50_000L) continue;
                    long v = normalizeVoltageUv(parseLong(pm.get("POWER_SUPPLY_VOLTAGE_NOW"), 0));
                    sumPumpIn += c;
                    sumPumpOutToIn += (v > 2_500_000L && v < vBus - 1_500_000L)
                            ? (c * v) / vBus
                            : ((snap.vBatUv > 2_500_000L && vBus > snap.vBatUv + 1_500_000L) ? (c * snap.vBatUv) / vBus : c);
                }

                long iUsbOutToIn = (snap.vBatUv > 2_500_000L && vBus > snap.vBatUv + 1_500_000L)
                        ? (iUsb * snap.vBatUv) / vBus : iUsb;
                long iPpsOutToIn = (snap.vBatUv > 2_500_000L && vBus > snap.vBatUv + 1_500_000L)
                        ? (iPps * snap.vBatUv) / vBus : iPps;

                // Only allow summing (iUsb + pump) when iUsb is small (< 600mA, i.e., auxiliary system buck only!)
                boolean usbIsAuxOnly = (iUsb < 600_000L);
                long[] cands = {
                        iUsb,
                        iUsbOutToIn,
                        iPps,
                        iPpsOutToIn,
                        sumPumpIn,
                        sumPumpOutToIn,
                        usbIsAuxOnly && iPps > 0 ? (iUsb + iPps) : 0L,
                        usbIsAuxOnly && iPpsOutToIn > 0 ? (iUsb + iPpsOutToIn) : 0L,
                        usbIsAuxOnly && sumPumpIn > 0 ? (iUsb + sumPumpIn) : 0L,
                        usbIsAuxOnly && sumPumpOutToIn > 0 ? (iUsb + sumPumpOutToIn) : 0L
                };

                long bestUa = iUsb;
                long bestErr = Long.MAX_VALUE;
                for (long cand : cands) {
                    if (cand < minValidUa) continue;
                    long err = Math.abs(cand - targetInUa);
                    if (err < bestErr) {
                        bestErr = err;
                        bestUa = cand;
                    }
                }
                if (bestErr != Long.MAX_VALUE) {
                    snap.iInUa = bestUa;
                    snap.hasLiveInputCurrent = true;
                }
            }
        }

        Map<String, String> buck = directPumpOn
                ? firstOnline(psyMap, "gcpm", "pca9468-mains", "main-charger", "sgm4154x_charger", "charger", "mtk-master-charger", "mt6360_chg", "mt6375-chg")
                : firstOnline(psyMap, "main-charger", "sgm4154x_charger", "gcpm", "charger", "mtk-master-charger", "mt6360_chg", "mt6375-chg");
        if (buck != null && snap.plugged) {
            long vChg = normalizeVoltageUv(parseLong(buck.get("POWER_SUPPLY_VOLTAGE_NOW"), 0));
            long iChg = normalizeUnsignedCurrentUa(parseLong(buck.get("POWER_SUPPLY_CURRENT_NOW"), 0));
            // If buck exposes a distinct NVDC V_SYS voltage strictly above V_bat while charging, record as real measured V_SYS
            if (vChg > 2_800_000L && vChg < 9_500_000L && vChg >= snap.vBatUv + 15_000L && vChg < snap.vBatUv + 500_000L) {
                snap.vSysUv = vChg;
                snap.vSysMeasured = true;
            }
            if (vChg <= 0) vChg = snap.vBatUv; // gcpm reports at V_sys ≈ V_bat
            if (vChg > 0 && iChg > 0 && !directPumpOn) {
                // CRITICAL PHYSICS CHECK: On Pixel (max77759) & several PMICs, main-charger/CURRENT_NOW
                // actually reports INPUT current (I_CHGIN at 9V!) while VOLTAGE_NOW reports V_bat (4.3V!).
                // On phones with a TRUE buck output sensor, I_buck_out != I_in (at 9V, I_out ≈ 1.9 * I_in)
                // and P_buck_out >= P_bat with 72%-98% efficiency -> automatically accepted as measured!
                boolean buckReportsInputCurr = false;
                if (snap.hasLiveVbus && snap.hasLiveInputCurrent && snap.vInUv > 0 && snap.iInUa > 50_000L) {
                    boolean hvInput = snap.vInUv > snap.vBatUv + 1_200_000L;
                    boolean exactSameRegister = (iChg == snap.iInUa);
                    boolean sameAsInputCurr = Math.abs(iChg - snap.iInUa) <= Math.max(40_000L, snap.iInUa / 12L);
                    long pInEst = (snap.vInUv / 1000L) * (snap.iInUa / 1000L) / 1000L;
                    long pChgEst = (vChg / 1000L) * (iChg / 1000L) / 1000L;
                    long pBatEst = snap.iBatUa > 0 ? ((snap.vBatUv / 1000L) * (snap.iBatUa / 1000L) / 1000L) : 0L;
                    boolean belowBat = pBatEst > 300L && pChgEst < pBatEst - 100L;
                    boolean bogusEff = pInEst > 1200L && (pChgEst * 100L < pInEst * 72L || pChgEst > pInEst + 300L);
                    if ((hvInput && sameAsInputCurr) || exactSameRegister || belowBat || bogusEff) {
                        buckReportsInputCurr = true;
                    }
                }
                if (!buckReportsInputCurr) {
                    snap.vChgUv = vChg;
                    snap.iChgUa = iChg;
                    snap.hasBuckOutput = true;
                }
            }
            String ct = buck.get("POWER_SUPPLY_CHARGE_TYPE");
            if (ct != null && !ct.isEmpty() && !"N/A".equals(ct)) snap.chargeType = ct;
        }

        // 4. Parse Live Per-Chip Thermal Sensors (from ThermalHAL + direct charge-pump sysfs temp)
        parseChipTemperatures(snap, psyMap, extra);

        // 5. Protocol Detection (USB Type, PD, PPS, QC/HVDCP, Wireless, AICL)
        detectProtocolsFromSysfs(snap, psyMap, activeInput, activeInputName, extra, isWireless);

        // 6. Charger & OS ThermalHAL Throttling Detection (strictly excluding end-of-charge CV battery taper)
        detectThrottling(snap, psyMap, activeInput, extra, androidStatus, healthCode);

        return rBatFgUohm;
    }

    private void parseChipTemperatures(TelemetrySnapshot snap, Map<String, Map<String, String>> psyMap,
                                       Map<String, String> extra) {
        String raw = extra.get("THERM_CHIPS");
        if (raw != null && !raw.isEmpty()) {
            for (String item : raw.split(",")) {
                int eq = item.indexOf('=');
                if (eq <= 0) continue;
                String k = item.substring(0, eq).trim();
                float v;
                try { v = Float.parseFloat(item.substring(eq + 1).trim()); } catch (Throwable t) { continue; }
                if (v < -30f || v > 140f) continue;
                switch (k) {
                    case "cpu": snap.tempCpuC = v; break;
                    case "gpu": snap.tempGpuC = v; break;
                    case "tpu": snap.tempTpuC = v; break;
                    case "pmic": snap.tempPmicC = v; break;
                    case "pump": snap.tempPumpC = v; break;
                    case "qi": snap.tempQiC = v; break;
                    case "skin": snap.tempSkinC = v; break;
                    case "disp": snap.tempDispC = v; break;
                }
            }
        }
        // Direct charge-pump IC die temp fallback (e.g. pca9468-mains reports POWER_SUPPLY_TEMP in °C or 0.1°C)
        if (Float.isNaN(snap.tempPumpC) && psyMap != null) {
            Map<String, String> pca = psyMap.get("pca9468-mains");
            if (pca != null) {
                long t = parseLong(pca.get("POWER_SUPPLY_TEMP"), Long.MIN_VALUE);
                if (t != Long.MIN_VALUE && t > 0) {
                    snap.tempPumpC = t > 120 ? (t / 10f) : (float) t;
                }
            }
        }
        // Samsung Charger PMIC temperature fallback (battery/chg_temp or ac/uevent POWER_SUPPLY_TEMP in 0.1°C)
        if (Float.isNaN(snap.tempPmicC) && extra != null) {
            long ct = parseLong(extra.get("BAT_chg_temp"), Long.MIN_VALUE);
            if (ct > 50 && ct < 1200) snap.tempPmicC = ct / 10f;
        }
        if (Float.isNaN(snap.tempPmicC) && psyMap != null) {
            Map<String, String> ac = psyMap.get("ac");
            if (ac != null) {
                long t = parseLong(ac.get("POWER_SUPPLY_TEMP"), Long.MIN_VALUE);
                if (t > 50 && t < 1200) snap.tempPmicC = t / 10f;
            }
        }
        // Exynos / Mali GPU TMU temperature fallback (/sys/kernel/gpu/gpu_tmu)
        if (Float.isNaN(snap.tempGpuC) && extra != null) {
            String gt = extra.get("GPU_TMU");
            if (gt != null && !gt.isEmpty()) {
                try {
                    float v = Float.parseFloat(gt.trim());
                    if (v > 5f && v < 140f) snap.tempGpuC = v;
                } catch (Throwable ignored) {}
            }
        }
        // Samsung AP/CPU thermistor fallback (/sys/devices/virtual/sec/sec-ap-thermistor/temperature in 0.1°C)
        if (Float.isNaN(snap.tempCpuC) && extra != null) {
            long ct = parseLong(extra.get("CPU_SEC_T"), Long.MIN_VALUE);
            if (ct > 50 && ct < 1200) snap.tempCpuC = ct / 10f;
        }
    }

    private void detectThrottling(TelemetrySnapshot snap, Map<String, Map<String, String>> psyMap,
                                  Map<String, String> activeInput, Map<String, String> extra,
                                  int androidStatus, int healthCode) {
        if (!snap.plugged) {
            resetThrottleState();
            return;
        }

        // A. Strict end-of-charge / battery CV taper / user charge limit exclusion
        long nowMs = snap.timestampMs > 0 ? snap.timestampMs : SystemClock.elapsedRealtime();
        String stage = extra.get("BAT_charge_stage");
        String stageUp = stage != null ? stage.toUpperCase(Locale.US) : "";
        long cvMaxUv = normalizeVoltageUv(parseLong(extra.get("BAT_constant_charge_voltage"), 0));
        long chgLimit = parseLong(extra.get("BAT_charge_limit"), -1);

        boolean isFull = "Chargée".equals(snap.statusStr)
                || androidStatus == BatteryManager.BATTERY_STATUS_FULL
                || snap.socPercent >= 99
                || stageUp.contains("DONE") || stageUp.contains("FULL");
        boolean isHighSoc = snap.socPercent >= 80;
        boolean isAtChargeLimit = (chgLimit > 0 && snap.socPercent >= chgLimit - 2);

        if (isFull || isAtChargeLimit) {
            snap.isEndOfChargeTaper = true;
            resetThrottleState();
            return;
        }

        // Update EMA-smoothed VBUS voltage & current so 1-second ADC noise never trips the alert.
        // Snap immediately on PD/QC voltage tier transitions (e.g. 5V <-> 9V <-> 12V) so handshake ramp never false-alerts!
        if (snap.hasLiveVbus && snap.vInUv > 0) {
            if (emaVInUv == 0 || Math.abs(snap.vInUv - emaVInUv) > 1_200_000L) {
                emaVInUv = snap.vInUv;
                emaIInUa = snap.hasLiveInputCurrent ? snap.iInUa : 0;
                throttleHitSinceMs = 0L;
            } else {
                emaVInUv = (emaVInUv * 3L + snap.vInUv) / 4L;
            }
        }
        if (snap.hasLiveInputCurrent && snap.iInUa > 0) {
            emaIInUa = (emaIInUa == 0) ? snap.iInUa : ((emaIInUa * 3L + snap.iInUa) / 4L);
        }

        // Read REAL phone thermal state from official Android APIs & ThermalHAL (ZERO guessed temperature thresholds!):
        // 1. PowerManager.getCurrentThermalStatus() (API 29+, works without ADB/Root on every Android 10+ phone!)
        // 2. BatteryManager.EXTRA_HEALTH (BATTERY_HEALTH_OVERHEAT / BATTERY_HEALTH_COLD)
        // 3. ThermalHAL TYPE_BATTERY cooling devices (fcc, dc_icl, charger, usbc-port, wlc_fcc) via ADB
        int thermalStatus = 0;
        if (Build.VERSION.SDK_INT >= 29 && powerManager != null) {
            try { thermalStatus = powerManager.getCurrentThermalStatus(); } catch (Throwable ignored) {}
        }
        boolean isWireless = (snap.pluggedType & BatteryManager.BATTERY_PLUGGED_WIRELESS) != 0
                || snap.activeProtocol.contains("Sans-fil");
        String thermCoolRaw = extra.get("THERM_COOL");
        String thermHotSensor = extra.get("THERM_HOT");
        int halCoolMax = 0;
        String halCoolSummary = "";
        if (thermCoolRaw != null && !thermCoolRaw.isEmpty()) {
            String[] parts = thermCoolRaw.split(",");
            StringBuilder cs = new StringBuilder();
            for (String p : parts) {
                int eq = p.indexOf('=');
                if (eq <= 0) continue;
                String cname = p.substring(0, eq).trim();
                int cval = (int) parseLong(p.substring(eq + 1), 0);
                if (cval <= 0) continue;
                // Ignore wireless-only cooler (wlc_fcc) when charging over wired USB
                if (!isWireless && cname.toLowerCase(Locale.US).startsWith("wlc")) continue;
                if (cval > halCoolMax) halCoolMax = cval;
                if (cs.length() > 0) cs.append(", ");
                cs.append(cname).append('=').append(cval);
            }
            halCoolSummary = cs.toString();
        }

        long batCcMaxUa = normalizeUnsignedCurrentUa(parseLong(extra.get("BAT_constant_charge_current"), 0));
        long gcpmCcMaxUa = -1L;
        if (psyMap != null) {
            Map<String, String> gcpm = psyMap.get("gcpm");
            if (gcpm != null && gcpm.containsKey("POWER_SUPPLY_CONSTANT_CHARGE_CURRENT_MAX")) {
                gcpmCcMaxUa = normalizeUnsignedCurrentUa(parseLong(gcpm.get("POWER_SUPPLY_CONSTANT_CHARGE_CURRENT_MAX"), 0));
            }
        }
        boolean osOverheat = (healthCode == BatteryManager.BATTERY_HEALTH_OVERHEAT);
        boolean osCold = (healthCode == BatteryManager.BATTERY_HEALTH_COLD);
        boolean halThermalActive = (thermalStatus >= 1) || osOverheat || (halCoolMax > 0);
        boolean statusNotCharging = "En pause".equals(snap.statusStr) || "Paused".equals(snap.statusStr)
                || androidStatus == BatteryManager.BATTERY_STATUS_NOT_CHARGING;

        // Thermal cutoff / pause below 98% SoC confirmed by phone's own ThermalHAL / PowerManager / BatteryHealth!
        boolean thermalChargeCutoff = halThermalActive && snap.socPercent < 98
                && (snap.iBatUa <= 80_000L || gcpmCcMaxUa == 0L || statusNotCharging);
        boolean thermalCcThrottled = halThermalActive && batCcMaxUa > 1_000_000L
                && gcpmCcMaxUa > 0L && gcpmCcMaxUa < (batCcMaxUa * 82L) / 100L;

        // Real hardware end-of-charge CV taper detection (uses actual CHARGE_TYPE / CV voltage instead of blind >=80% cutoff!):
        // - True CV taper has CHARGE_TYPE=Taper/Trickle OR V_bat within 35mV of CV ceiling (e.g. >=4.415V on 4.45V cell).
        // - Critically, CV taper NEVER causes VBUS voltage sag (it reduces current, so VBUS rises back toward 5.0V!).
        boolean isTaperType = snap.socPercent >= 78
                && ("Taper".equalsIgnoreCase(snap.chargeType) || "Trickle".equalsIgnoreCase(snap.chargeType));
        boolean isCvStage = snap.socPercent >= 78
                && (stageUp.contains("CV") || stageUp.contains("TAPER"));
        long defaultCv = (snap.vBatUv > 6_000_000L) ? 8_760_000L : 4_410_000L;
        long cvCutoff = (cvMaxUv > 3_800_000L) ? (cvMaxUv - 35_000L) : defaultCv;
        if (throttledLatched) cvCutoff += 35_000L;
        boolean isNearCvVolt = snap.socPercent >= 78 && snap.vBatUv >= cvCutoff;
        boolean isRealCvTaper = isTaperType || isCvStage || isNearCvVolt
                || (!snap.hasLiveVbus && snap.chargeType.isEmpty() && isHighSoc);

        boolean inputActivelyDrawing = snap.hasLiveInputCurrent && snap.iInUa >= 150_000L;
        boolean isRealPause = !thermalChargeCutoff && statusNotCharging
                && (!inputActivelyDrawing || snap.socPercent >= 78);

        // Detect High-Voltage Fast Charge (9V/12V/15V/20V PD / QC) and Variable-Voltage PPS
        boolean isPpsActive = snap.activeProtocol.contains("PPS")
                || snap.protocolBadges.contains("PD PPS Actif")
                || snap.protocolBadges.contains("PD PPS Active")
                || snap.protocolBadges.contains("Charge Directe (2:1)")
                || snap.protocolBadges.contains("Direct Charge (2:1)")
                || (snap.vInMaxUv > 9_500_000L && emaVInUv >= 7_500_000L);
        boolean isHvFastCharge = (emaVInUv >= 7_200_000L) || (snap.vInMaxUv >= 7_500_000L && !snap.hasLiveVbus);

        long currRatioThresh = throttledLatched ? 89L : 78L;
        // Tangible hardware VINDPM / AICL voltage-collapse thresholds:
        // - 5V: hardware AICL kicks in at ~4.50-4.66V (-340mV ON / -240mV OFF; normal cable drop at 4.75V is NOT throttling!)
        // - 9V+ Fixed PD: -9% ON / -6% OFF
        long sagThreshUv = isHvFastCharge
                ? (snap.vInMaxUv * (throttledLatched ? 60L : 90L)) / 1000L
                : (throttledLatched ? 240_000L : 340_000L);
        long severeSagThreshUv = isHvFastCharge
                ? (snap.vInMaxUv * (throttledLatched ? 85L : 115L)) / 1000L
                : (throttledLatched ? 280_000L : 380_000L);
        int minPct = throttledLatched ? 10 : 18;
        int minGenericPct = throttledLatched ? 11 : 22;

        boolean vbusSag = !isPpsActive && !isRealCvTaper && snap.hasLiveVbus && snap.vInMaxUv >= 4_800_000L && emaVInUv > 0
                && emaVInUv <= snap.vInMaxUv - sagThreshUv;
        boolean severeVbusSag = !isPpsActive && !isRealCvTaper && snap.hasLiveVbus && snap.vInMaxUv >= 4_800_000L && emaVInUv > 0
                && emaVInUv <= snap.vInMaxUv - severeSagThreshUv;
        boolean inputCurrReduced = snap.hasLiveInputCurrent && snap.iInMaxUa >= 500_000L
                && emaIInUa > 50_000L && emaIInUa < (snap.iInMaxUa * currRatioThresh) / 100L;

        // Build concise phone-native thermal detail string (exact ThermalHAL sensor + cooling state!)
        String thermDetail = buildThermalDetail(thermalStatus, thermHotSensor, halCoolSummary, snap.tempDeciC);

        // Evaluate raw condition using TANGIBLE HARDWARE CONSTRAINTS ONLY:
        // - In real CV taper (CHARGE_TYPE=Taper/Trickle or V_bat >= CV-35mV), the battery itself limits current!
        //   Only an explicit thermal charge suspension (Not charging / 0mA below 98%) alerts during CV taper.
        // - Outside CV taper: hardware AICL (actually pinned >=82% of limit), hardware VINDPM/VBUS collapse (<=4.66V on 5V),
        //   or tangible ThermalHAL throttle (gcpm CC cut, ThermalStatus>=2 MODERATE, or BATTERY_HEALTH_OVERHEAT).
        boolean rawHit = false;
        int rawPct = 0;
        String rawReason = "";

        if (thermalChargeCutoff) {
            rawHit = true;
            rawPct = 100;
            rawReason = I18n.t("Protection thermique ", "Thermal protection ") + thermDetail + I18n.t(" — charge suspendue", " — charging paused");
        } else if (!isRealPause && !isRealCvTaper) {
            if (snap.aiclActive && snap.iInMaxUa > 0 && snap.iInputLimitUa > 0) {
                int pct = (int) Math.round(100.0 * (snap.iInMaxUa - snap.iInputLimitUa) / snap.iInMaxUa);
                if (pct >= minPct) {
                    rawHit = true;
                    rawPct = Math.min(99, pct);
                    String vStr = snap.hasLiveVbus
                            ? (" (VBUS " + Fmt.v2(emaVInUv) + ", AICL " + (snap.iInputLimitUa / 1000L) + "mA/" + (snap.iInMaxUa / 1000L) + "mA)")
                            : (" (AICL " + (snap.iInputLimitUa / 1000L) + "mA/" + (snap.iInMaxUa / 1000L) + "mA)");
                    rawReason = I18n.t("Chute de tension borne/câble", "Charger/cable voltage drop") + vStr;
                }
            } else if ((vbusSag && (inputCurrReduced || !isHvFastCharge)) || severeVbusSag) {
                int pct = (!isHvFastCharge && snap.iInMaxUa > 0 && emaIInUa > 0 && emaIInUa < snap.iInMaxUa)
                        ? (int) Math.round(100.0 * (snap.iInMaxUa - emaIInUa) / snap.iInMaxUa)
                        : (int) Math.round(100.0 * (snap.vInMaxUv - emaVInUv) / snap.vInMaxUv);
                if (pct >= minPct || severeVbusSag) {
                    rawHit = true;
                    rawPct = Math.max(5, Math.min(99, pct));
                    String extraTherm = (thermalStatus >= 2 || thermalCcThrottled) ? (" + " + thermDetail) : "";
                    rawReason = I18n.t("Tension borne trop basse (", "Input voltage too low (") + Fmt.v2(emaVInUv) + " vs " + Fmt.v1(snap.vInMaxUv) + ")" + extraTherm;
                }
            } else if (halThermalActive && (thermalCcThrottled || thermalStatus >= 2 || osOverheat)) {
                int pct;
                if (thermalCcThrottled) {
                    pct = (int) Math.round(100.0 * (batCcMaxUa - gcpmCcMaxUa) / batCcMaxUa);
                } else if (!isHvFastCharge && inputCurrReduced) {
                    pct = (int) Math.round(100.0 * (snap.iInMaxUa - emaIInUa) / snap.iInMaxUa);
                } else {
                    int sev = Math.max(thermalStatus, halCoolMax);
                    pct = sev >= 4 ? 90 : (sev == 3 ? 70 : 45);
                }
                rawHit = true;
                rawPct = Math.max(15, Math.min(99, pct));
                rawReason = I18n.t("Protection thermique ", "Thermal protection ") + thermDetail;
            } else if (osCold) {
                int pct = (!isHvFastCharge && inputCurrReduced && snap.iInMaxUa > 0)
                        ? (int) Math.round(100.0 * (snap.iInMaxUa - emaIInUa) / snap.iInMaxUa)
                        : 50;
                rawHit = true;
                rawPct = Math.max(15, Math.min(99, pct));
                rawReason = I18n.t("Température batterie basse — COLD (", "Low battery temp — COLD (") + Fmt.d1(snap.tempDeciC) + "°C)";
            } else if (!isHighSoc && !isHvFastCharge && !isPpsActive && inputCurrReduced) {
                int pct = (int) Math.round(100.0 * (snap.iInMaxUa - emaIInUa) / snap.iInMaxUa);
                if (pct >= minGenericPct) {
                    rawHit = true;
                    rawPct = Math.min(99, pct);
                    String nc = extra.get("USB_non_compliant");
                    boolean nonComp = nc != null && nc.contains("missing_rp");
                    rawReason = (nonComp ? I18n.t("Câble/chargeur USB-C non conforme (", "Non-compliant USB-C cable/charger (")
                            : I18n.t("Chargeur ou câble limité (", "Limited charger or cable ("))
                            + Fmt.a2(emaIInUa) + " / " + Fmt.a2(snap.iInMaxUa) + ")";
                }
            } else if (!isHighSoc) {
                String usbType = activeInput != null ? extractBracketed(activeInput.get("POWER_SUPPLY_USB_TYPE")) : "";
                if ("SDP".equalsIgnoreCase(usbType) && snap.iInMaxUa > 0 && snap.iInMaxUa <= 550_000L) {
                    rawHit = true;
                    rawPct = 67;
                    rawReason = I18n.t("Port USB lent (SDP 500 mA max — câble data / PC)", "Slow USB port (SDP 500 mA max — PC / data cable)");
                }
            }
        }

        // Wall-clock time debounce (independent of 0.5s / 1s / 2s refresh rate!):
        // - Must stay triggered for >= 2.5s continuously to turn ON
        // - Must stay completely clear for >= 10.0s continuously to turn OFF -> ZERO intermittent blinking!
        if (rawHit) {
            if (throttleHitSinceMs == 0L) throttleHitSinceMs = nowMs;
            throttleClearSinceMs = 0L;
            latchedThrottlePct = (latchedThrottlePct == 0) ? rawPct : ((latchedThrottlePct * 3 + rawPct) / 4);
            latchedThrottleReason = rawReason;
            if (nowMs - throttleHitSinceMs >= 2_500L) {
                throttledLatched = true;
            }
        } else {
            throttleHitSinceMs = 0L;
            if (throttledLatched) {
                if (throttleClearSinceMs == 0L) throttleClearSinceMs = nowMs;
                if (nowMs - throttleClearSinceMs >= 10_000L) {
                    throttledLatched = false;
                    throttleClearSinceMs = 0L;
                    latchedThrottlePct = 0;
                    latchedThrottleReason = "";
                }
            }
        }

        if (throttledLatched && latchedThrottlePct > 0) {
            snap.isThrottled = true;
            snap.throttlePercent = latchedThrottlePct;
            snap.throttleReason = latchedThrottleReason;
        }
    }

    private static String buildThermalDetail(int thermalStatus, String hotSensor, String coolSummary, int batDeciC) {
        StringBuilder sb = new StringBuilder("ThermalHAL");
        if (thermalStatus > 0) sb.append(I18n.t(" Niv.", " Lvl.")).append(thermalStatus);
        sb.append(" (");
        if (hotSensor != null && !hotSensor.isEmpty()) {
            sb.append(hotSensor);
        } else {
            sb.append("Bat ").append(Fmt.d1(batDeciC)).append("°C");
        }
        if (coolSummary != null && !coolSummary.isEmpty()) {
            sb.append(" • ").append(coolSummary);
        }
        sb.append(')');
        return sb.toString();
    }

    private void resetThrottleState() {
        throttledLatched = false;
        throttleHitSinceMs = 0L;
        throttleClearSinceMs = 0L;
        latchedThrottlePct = 0;
        latchedThrottleReason = "";
        emaVInUv = 0;
        emaIInUa = 0;
    }

    private void detectProtocolsFromSysfs(TelemetrySnapshot snap, Map<String, Map<String, String>> psyMap,
                                          Map<String, String> activeInput, String activeInputName,
                                          Map<String, String> extra, boolean isWireless) {
        if (!snap.plugged) {
            snap.activeProtocol = I18n.t("Sur batterie", "On battery");
            snap.protocolBadges.add(I18n.t("Débranché", "Unplugged"));
            return;
        }

        String primary = "";
        boolean hasDirectPump = false;
        for (Map.Entry<String, Map<String, String>> e : psyMap.entrySet()) {
            if ("1".equals(e.getValue().get("POWER_SUPPLY_ONLINE")) && isPumpPsy(e.getKey())) {
                hasDirectPump = true;
                addUnique(snap.protocolBadges, I18n.t("Charge Directe (2:1)", "Direct Charge (2:1)"));
                if (!isWireless && primary.isEmpty()) {
                    primary = e.getKey().toLowerCase(Locale.US).contains("vooc") ? "SuperVOOC / VOOC" : I18n.t("Charge Directe (PPS)", "Direct Charge (PPS)");
                }
                break;
            }
        }

        if (isWireless) {
            String details = extra.get("BAT_charge_details");
            if (details != null && details.startsWith("A:")) {
                String[] parts = details.substring(2).trim().split(",");
                if (parts.length >= 1) {
                    String raw = parts[0].trim().toUpperCase(Locale.US);
                    if (raw.contains("WLC_EPP") || raw.contains("EPP")) primary = I18n.t("Sans-fil Qi EPP", "Wireless Qi EPP");
                    else if (raw.contains("WLC_BPP") || raw.contains("BPP")) primary = I18n.t("Sans-fil Qi BPP", "Wireless Qi BPP");
                    else if (raw.contains("WLC_EXT") || raw.contains("WLC_PRO")) primary = I18n.t("Sans-fil Qi Rapide", "Fast Wireless Qi");
                    else if (raw.contains("WLC") || raw.contains("WIRELESS")) primary = I18n.t("Sans-fil (Qi)", "Wireless (Qi)");
                }
            }
            if (primary.isEmpty()) {
                boolean epp = hasDirectPump || snap.vInUv >= 7_500_000L || snap.vInMaxUv >= 8_000_000L;
                primary = epp ? I18n.t("Sans-fil Qi EPP", "Wireless Qi EPP") : I18n.t("Sans-fil (Qi)", "Wireless (Qi)");
            }
            addUnique(snap.protocolBadges, I18n.t("Sans-fil Qi", "Wireless Qi"));
            if (snap.vInUv >= 7_500_000L || snap.vInMaxUv >= 8_000_000L) {
                addUnique(snap.protocolBadges, I18n.t("EPP Haute Tension", "EPP High Voltage"));
            }
        } else {
            Map<String, String> pps = psyMap.get("gcpm_pps");
            if (pps != null && "1".equals(pps.get("POWER_SUPPLY_ONLINE"))) {
                primary = "USB PD PPS";
                addUnique(snap.protocolBadges, I18n.t("PD PPS Actif", "PD PPS Active"));
            }

            for (Map.Entry<String, Map<String, String>> e : psyMap.entrySet()) {
                if (e.getKey().startsWith("tcpm-source-psy")) {
                    Map<String, String> m = e.getValue();
                    String ut = extractBracketed(m.get("POWER_SUPPLY_USB_TYPE"));
                    if ("1".equals(m.get("POWER_SUPPLY_ONLINE"))) {
                        if ("PD_PPS".equals(ut)) primary = "USB PD PPS";
                        else if ("PD".equals(ut)) primary = "USB Power Delivery";
                        else if (!ut.isEmpty()) primary = "USB Type-" + ut;
                    }
                    String allUt = m.get("POWER_SUPPLY_USB_TYPE");
                    if (allUt != null) {
                        if (allUt.contains("PD_PPS")) snap.protocolBadges.add(I18n.t("PPS Supporté", "PPS Supported"));
                        else if (allUt.contains("PD")) snap.protocolBadges.add(I18n.t("USB-PD Supporté", "USB-PD Supported"));
                    }
                }
            }

            // Check USB node usb_type / real_type / pd_active / quick_charge_type
            String realType = extra.get("USB_real_type");
            String pdActive = extra.get("USB_pd_active");
            String qcType = extra.get("USB_quick_charge_type");
            if (realType != null && !realType.isEmpty() && !"Unknown".equalsIgnoreCase(realType)) {
                if (primary.isEmpty()) primary = prettifyProtocol(realType);
                snap.protocolBadges.add(prettifyProtocol(realType));
            }
            if ("2".equals(pdActive) || "1".equals(pdActive)) {
                if (primary.isEmpty()) primary = "2".equals(pdActive) ? "USB PD PPS" : "USB PD";
                snap.protocolBadges.add("2".equals(pdActive) ? "PD PPS" : "USB PD");
            }
            if (qcType != null && !qcType.isEmpty() && !"0".equals(qcType)) {
                snap.protocolBadges.add("QC / HVDCP (" + qcType + ")");
            }

            if (activeInput != null) {
                String usbType = extractBracketed(activeInput.get("POWER_SUPPLY_USB_TYPE"));
                String psyType = activeInput.get("POWER_SUPPLY_TYPE");
                if (primary.isEmpty()) {
                    if ("wireless".equals(activeInputName) || "wlc".equals(activeInputName) || "Wireless".equalsIgnoreCase(psyType)) {
                        primary = "Sans-fil (Qi / EPP)";
                    } else if (!usbType.isEmpty() && !"Unknown".equalsIgnoreCase(usbType)) {
                        primary = prettifyProtocol(usbType);
                    } else if (psyType != null && !psyType.isEmpty() && !"Unknown".equalsIgnoreCase(psyType)) {
                        primary = prettifyProtocol(psyType);
                    }
                }
                if (!usbType.isEmpty() && !"Unknown".equalsIgnoreCase(usbType)) {
                    addUnique(snap.protocolBadges, "USB " + usbType);
                }
            }

            // Parse Pixel charge_details header: "A: USB_DCP,3,5000,1500"
            String details = extra.get("BAT_charge_details");
            if (details != null && details.startsWith("A:")) {
                String[] parts = details.substring(2).trim().split(",");
                if (parts.length >= 1 && !parts[0].trim().isEmpty()) {
                    String p = prettifyProtocol(parts[0].trim());
                    if (primary.isEmpty()) primary = p;
                    addUnique(snap.protocolBadges, p);
                }
            }

            // Check Unisoc/Samsung fast-charger power_supply (NEVER copy static 20V IC rating into vInMaxUv!)
            Map<String, String> scFast = psyMap.get("sc2730_fast_charger");
            if (scFast != null) {
                String fUt = extractBracketed(scFast.get("POWER_SUPPLY_USB_TYPE"));
                boolean fOn = "1".equals(scFast.get("POWER_SUPPLY_ONLINE"));
                boolean hvLive = snap.hasLiveVbus && snap.vInUv >= 7_200_000L;
                if (hvLive || (fOn && fUt != null && (fUt.contains("AFC") || fUt.contains("SFCP") || fUt.contains("PD") || fUt.contains("FAST")))) {
                    primary = (fUt != null && fUt.contains("PD")) ? "USB Power Delivery" : "Samsung AFC / Fast Charge";
                    addUnique(snap.protocolBadges, I18n.t("Charge Rapide", "Fast Charge"));
                    if (hvLive) addUnique(snap.protocolBadges, "HV " + Fmt.v1(snap.vInUv));
                }
            } else if (snap.hasLiveVbus && snap.vInUv >= 7_200_000L && (primary.isEmpty() || "USB Standard".equals(primary) || primary.contains("DCP"))) {
                primary = I18n.t("Charge Rapide HV (", "HV Fast Charge (") + Fmt.v1(snap.vInUv) + ")";
                addUnique(snap.protocolBadges, I18n.t("Charge Rapide", "Fast Charge"));
            }

            if (primary.isEmpty()) primary = "USB Standard";
            if (!cachedPdRevision.isEmpty()) {
                addUnique(snap.protocolBadges, "USB PD " + cachedPdRevision);
            }
        }
        snap.activeProtocol = primary;

        if (snap.vInMaxUv > 0 && snap.iInMaxUa > 0) {
            addUnique(snap.protocolBadges, "Max " + Fmt.v1(snap.vInMaxUv) + " • " + Fmt.a2(snap.iInMaxUa)
                    + " (" + Fmt.f1((snap.vInMaxUv / 1e6) * (snap.iInMaxUa / 1e6)) + "W)");
        }
        if (snap.aiclActive) {
            addUnique(snap.protocolBadges, I18n.t("AICL bridé ", "AICL limited ") + (snap.iInputLimitUa / 1000L) + "mA");
        }
        if (!snap.chargeType.isEmpty()) {
            addUnique(snap.protocolBadges, "Mode " + snap.chargeType);
        }
    }

    private void populateFallbackProtocols(TelemetrySnapshot snap) {
        if (!snap.plugged) {
            snap.activeProtocol = I18n.t("Sur batterie", "On battery");
            snap.protocolBadges.add(I18n.t("Débranché", "Unplugged"));
            return;
        }
        if ((snap.pluggedType & BatteryManager.BATTERY_PLUGGED_WIRELESS) != 0) {
            snap.activeProtocol = I18n.t("Sans-fil (Qi)", "Wireless (Qi)");
            snap.protocolBadges.add(I18n.t("Sans-fil", "Wireless"));
        } else if ((snap.pluggedType & BatteryManager.BATTERY_PLUGGED_USB) != 0) {
            snap.activeProtocol = I18n.t("USB SDP (Port PC)", "USB SDP (PC Port)");
            snap.protocolBadges.add("USB Data/SDP");
        } else if ((snap.pluggedType & BatteryManager.BATTERY_PLUGGED_AC) != 0) {
            boolean hasAfc = false;
            for (TelemetrySnapshot.ChipInfo c : cachedChips) {
                String m = (c.role + " " + c.model).toLowerCase(Locale.US);
                if (m.contains("afc") || m.contains("fast charge")) { hasAfc = true; break; }
            }
            boolean hvFast = snap.vInMaxUv >= 8_500_000L
                    || snap.pInMw >= 11_000L
                    || snap.pBatMw >= 9_500L;
            if (hvFast) {
                snap.activeProtocol = hasAfc ? I18n.t("Charge Rapide (Samsung AFC / HV)", "Fast Charge (Samsung AFC / HV)")
                        : I18n.t("Charge Rapide HV (PD / QC)", "HV Fast Charge (PD / QC)");
                snap.protocolBadges.add(I18n.t("Charge Rapide", "Fast Charge"));
                snap.protocolBadges.add(hasAfc ? "AFC / HV ~9V" : I18n.t("Haute Tension", "High Voltage"));
            } else {
                snap.activeProtocol = I18n.t("Adaptateur Secteur (DCP / 5V)", "AC Wall Adapter (DCP / 5V)");
                snap.protocolBadges.add(I18n.t("Secteur AC", "AC Mains"));
                if (hasAfc) snap.protocolBadges.add(I18n.t("AFC supporté", "AFC supported"));
            }
        } else {
            snap.activeProtocol = I18n.t("Chargeur Connecté", "Charger Connected");
        }
        if (snap.vInMaxUv > 0 && snap.iInMaxUa > 0) {
            snap.protocolBadges.add(I18n.t("Négocié ", "Negotiated ") + Fmt.v1(snap.vInMaxUv) + " • " + Fmt.a2(snap.iInMaxUa));
        }
    }

    private void parseDiscovery(List<String> lines) {
        cachedChips.clear();
        cachedPdProfiles.clear();
        cachedPdRevision = "";
        Map<String, TelemetrySnapshot.ChipInfo> dedup = new LinkedHashMap<>();

        String blName = "";
        String blPath = "";
        boolean qcomHasPump = false;
        boolean qcomHasWls = false;
        for (String line : lines) {
            if (line.startsWith("@SOC:")) {
                cachedSocString = line.substring(5).trim();
            } else if (line.startsWith("@QCOM_BAT:")) {
                String v = line.substring(10).trim();
                if ("pump".equals(v)) qcomHasPump = true;
                else if ("wls".equals(v)) qcomHasWls = true;
            } else if (line.startsWith("@GPU_RANGE:")) {
                String[] gp = line.substring(11).split("\\|", -1);
                if (gp.length >= 2) {
                    int mn = (int) parseLong(gp[0], 0);
                    int mx = (int) parseLong(gp[1], 0);
                    if (mn > 0 && mx > mn) {
                        cachedGpuMinMhz = mn;
                        cachedGpuMaxMhz = mx;
                    }
                }
            } else if (line.startsWith("@BL_NAME:")) {
                String[] bp = line.substring(9).split("\\|", -1);
                if (bp.length >= 1) blName = bp[0].trim();
                if (bp.length >= 2) blPath = bp[1].trim();
            } else if (line.startsWith("@BAT_LEARNED_MAH:")) {
                long mah = parseLong(line.substring(17).trim(), 0);
                if (mah >= 500 && mah <= 20000) cachedLearnedFullUah = mah * 1000L;
            } else if (line.startsWith("@BAT_CYCLE:")) {
                int cyc = (int) parseLong(line.substring(11).trim(), -1);
                if (cyc > 0) cachedCycleCount = cyc;
            } else if (line.startsWith("@BAT_DISCH_LVL:")) {
                long dl = parseLong(line.substring(15).trim(), -1);
                if (dl >= 100 && cachedCycleCount < 0) cachedCycleCount = (int) (dl / 100L);
            } else if (line.startsWith("@BAT_ASOC:")) {
                int asoc = (int) parseLong(line.substring(10).trim(), -1);
                if (asoc >= 1 && asoc <= 100) cachedAsocPct = asoc;
            } else if (line.startsWith("@CPU_STAT:")) {
                subsystemEstimator.primeCpuStat(line.substring(10).trim());
            } else if (line.startsWith("@PD_REV:")) {
                String rev = line.substring(8).trim();
                if (!rev.isEmpty()) cachedPdRevision = rev;
            } else if (line.startsWith("@PD_CAP:")) {
                String[] parts = line.substring(8).split("\\|", -1);
                if (parts.length >= 3) {
                    long mv = parseLong(parts[1], 0);
                    long ma = parseLong(parts[2], 0);
                    if (mv > 0 && ma > 0) {
                        addUnique(cachedPdProfiles, Fmt.v1(mv * 1000L) + " / " + Fmt.a2(ma * 1000L));
                    }
                }
            } else if (line.startsWith("@CHIP:")) {
                String[] parts = line.substring(6).split("\\|", -1);
                if (parts.length >= 4) {
                    String psyName = parts[0].trim();
                    String realPath = parts[1].trim();
                    String devName = parts[2].trim();
                    String modalias = parts[3].trim();
                    classifyChip(dedup, psyName, realPath, devName, modalias);
                }
            } else if (line.startsWith("@DRV:")) {
                String[] parts = line.substring(5).split("\\|", -1);
                if (parts.length >= 3) {
                    String rp = parts.length >= 4 ? parts[3].trim() : "";
                    classifyBoundDriver(dedup, parts[0].trim(), parts[1].trim(), parts[2].trim(), rp);
                }
            }
        }

        // Also run direct bound-driver & SystemProperties scan (covers SELinux-blocked power_supply OEMs!)
        scanLocalBoundDrivers(dedup);
        if (qcomHasPump || new File("/sys/class/qcom-battery/charge_pump_enable").exists()) {
            if (!hasRole(dedup, "Chargeur Direct / PPS")) {
                dedup.put("cp_qcom", new TelemetrySnapshot.ChipInfo("Chargeur Direct / PPS",
                        "Qualcomm Direct Charge Pump (2:1)", "qcom-battery • Bus SPMI / GLINK"));
            }
        }
        if (qcomHasWls || new File("/sys/class/qcom-battery/wls_en").exists()) {
            if (!hasRole(dedup, "Chargeur Sans-Fil (WLC)")) {
                dedup.put("wlc_qcom", new TelemetrySnapshot.ChipInfo("Chargeur Sans-Fil (WLC)",
                        "Contrôleur Qi Sans-fil (WLC)", "qcom,pmic_glink • Bus GLINK / I2C"));
            }
        }
        ensureBacklightDisplayChip(dedup, blName, blPath);
        ensureIntegratedCpuBuck(dedup);

        // Add SoC chip entry with bus communication label
        String soc = buildSocModelName();
        dedup.put("soc", new TelemetrySnapshot.ChipInfo("SoC / Plateforme", soc,
                Build.MANUFACTURER + " " + Build.MODEL + " (" + Build.DEVICE + ") • Bus SoC (AXI/APB)"));

        cachedChips.addAll(dedup.values());
    }

    private void classifyChip(Map<String, TelemetrySnapshot.ChipInfo> out,
                              String psyName, String realPath, String devName, String modalias) {
        String bus = extractBusAddress(realPath);
        String compat = extractCompatible(modalias);
        String raw = !compat.isEmpty() ? compat : (!devName.isEmpty() ? devName : psyName);
        String lowPsy = psyName.toLowerCase(Locale.US);
        String lowRaw = raw.toLowerCase(Locale.US);
        if (raw.isEmpty() || "battery".equals(lowPsy) || "dc".equals(lowPsy) || "gcpm_pps".equals(lowPsy)
                || "ps".equals(lowPsy) || "otg".equals(lowPsy) || lowPsy.contains("muic") || lowPsy.contains("pmeter")
                || "charger-manager".equalsIgnoreCase(raw) || "charger-manager".equalsIgnoreCase(devName)) return;

        String role;
        String key;
        if (lowPsy.contains("usbpd") || lowRaw.contains("usbpd")
                || lowPsy.contains("tcpc") || lowPsy.equals("usb") || lowRaw.contains("tcpc") || lowRaw.contains("fusb") || lowRaw.contains("rt171")) {
            role = "Contrôleur USB-C / PD";
            key = "tcpc_" + bus;
            if (!bus.isEmpty()) out.remove("tcpc_");
            else if (hasRole(out, role)) return;
        } else if (lowPsy.contains("pca946") || lowRaw.contains("pca946") || lowRaw.contains("sc855") || lowRaw.contains("ln800") || lowRaw.contains("bq259") || lowRaw.contains("nu210")) {
            role = "Chargeur Direct / PPS";
            key = "cp_" + bus;
        } else if (lowPsy.contains("fg") || lowPsy.contains("gauge") || lowPsy.equals("bms")
                || lowRaw.contains("max172") || lowRaw.contains("fg") || lowRaw.contains("gauge") || lowRaw.contains("cw201") || lowRaw.contains("bq27") || lowRaw.contains("qbg")) {
            role = "Fuel Gauge (Jauge)";
            key = "fg_" + bus;
        } else if (lowPsy.contains("wireless") || lowPsy.contains("wlc")) {
            // Samsung sec-battery creates a virtual /platform/battery/power_supply/wireless stub even on phones with NO Qi IC/coil!
            // Only report a wireless controller when backed by a real hardware bus (I2C/SPMI/SPI) or identified IC/DT node.
            if (bus.isEmpty() && devName.isEmpty() && modalias.isEmpty()) return;
            role = "Chargeur Sans-Fil (WLC)";
            key = "wlc_" + bus;
        } else if (lowPsy.contains("main-charger") || lowPsy.contains("charger") || lowRaw.contains("chrg") || lowRaw.contains("smb") || lowRaw.contains("mt63") || lowRaw.contains("bq258") || lowRaw.contains("s2mu")) {
            role = "PMIC Chargeur (Buck)";
            key = "chg_" + bus;
        } else if (lowPsy.equals("gcpm")) {
            role = "Power Manager (CPM)";
            key = "cpm";
        } else {
            return;
        }

        String prettyModel = prettifyChipName(raw, psyName);
        String comm = bus.isEmpty() ? inferCommBus(raw, realPath, "plat") : bus;
        String detail = comm.isEmpty() ? raw : (raw + " • " + comm);
        if (!out.containsKey(key)) {
            out.put(key, new TelemetrySnapshot.ChipInfo(role, prettyModel, detail));
        }
    }

    private void buildFallbackHardwareInfo() {
        cachedChips.clear();
        Map<String, TelemetrySnapshot.ChipInfo> dedup = new LinkedHashMap<>();
        scanLocalBoundDrivers(dedup);
        if (new File("/sys/class/qcom-battery/charge_pump_enable").exists() && !hasRole(dedup, "Chargeur Direct / PPS")) {
            dedup.put("cp_qcom", new TelemetrySnapshot.ChipInfo("Chargeur Direct / PPS",
                    "Qualcomm Direct Charge Pump (2:1)", "qcom-battery • Bus SPMI / GLINK"));
        }
        if (new File("/sys/class/qcom-battery/wls_en").exists()
                && !hasRole(dedup, "Chargeur Sans-Fil (WLC)")) {
            dedup.put("wlc_qcom", new TelemetrySnapshot.ChipInfo("Chargeur Sans-Fil (WLC)",
                    "Contrôleur Qi Sans-fil (WLC)", "qcom,pmic_glink • Bus GLINK / I2C"));
        }
        ensureBacklightDisplayChip(dedup, "", "");
        ensureIntegratedCpuBuck(dedup);
        dedup.put("soc", new TelemetrySnapshot.ChipInfo(
                "SoC / Plateforme",
                buildSocModelName(),
                Build.MANUFACTURER + " " + Build.MODEL + " (" + Build.DEVICE + ") • Bus SoC (AXI/APB)"));
        cachedChips.addAll(dedup.values());
    }

    /**
     * Universal zero-privilege hardware discovery: inspects physically bound Linux kernel drivers
     * in /sys/bus/i2c/drivers & /sys/bus/platform/drivers + SystemProperties (works even without ADB/Shizuku!).
     */
    private void scanLocalBoundDrivers(Map<String, TelemetrySnapshot.ChipInfo> out) {
        scanLocalBus(out, "/sys/bus/i2c/drivers", "i2c");
        scanLocalBus(out, "/sys/bus/platform/drivers", "plat");
        scanLocalBus(out, "/sys/bus/spmi/drivers", "spmi");
        String pmicId = getSysProp("ro.boot.pmic.chipid");
        if (!pmicId.isEmpty() && !hasRole(out, "PMIC Principal") && !hasRole(out, "PMIC Chargeur (Buck)")) {
            String pmName = pmicId.matches("\\d{4}") ? ("Unisoc SC" + pmicId + " PMIC") : ("PMIC " + pmicId);
            out.put("pmic_prop", new TelemetrySnapshot.ChipInfo("PMIC Principal", pmName, "ro.boot.pmic.chipid = " + pmicId + " • Bus SPI"));
        }
    }

    private void ensureBacklightDisplayChip(Map<String, TelemetrySnapshot.ChipInfo> out, String blName, String blPath) {
        if (hasRole(out, "Convertisseur Boost (Écran)")) return;
        String bn = blName;
        String bp = blPath;
        if (bn == null || bn.isEmpty()) {
            File[] bls = new File("/sys/class/backlight").listFiles();
            if (bls != null && bls.length > 0) {
                bn = bls[0].getName();
                try { bp = bls[0].getCanonicalPath(); } catch (Throwable ignored) {}
            } else if (existsNoFollow("/sys/class/backlight/panel")) {
                bn = "panel";
                bp = "/sys/class/backlight/panel";
            } else if (existsNoFollow("/sys/class/backlight/panel0-backlight")) {
                bn = "panel0-backlight";
                bp = "/sys/class/backlight/panel0-backlight";
            }
        }
        if (bn != null && !bn.isEmpty()) {
            String low = (bn + " " + bp).toLowerCase(Locale.US);
            String bus = low.contains("dsi") ? "Bus MIPI-DSI" : (low.contains("spmi") ? "Bus SPMI" : "Bus Platform (PWM/DSI)");
            String model = low.contains("panel") ? "Contrôleur OLED/DSI (" + bn + ")" : "Rétroéclairage (" + bn + ")";
            out.put("disp_bl", new TelemetrySnapshot.ChipInfo("Convertisseur Boost (Écran)", model, bn + " • " + bus));
        }
    }

    private void ensureIntegratedCpuBuck(Map<String, TelemetrySnapshot.ChipInfo> out) {
        if (hasRole(out, "Régulateur CPU (Buck)")) return;
        for (TelemetrySnapshot.ChipInfo c : out.values()) {
            if ("PMIC Principal".equals(c.role)) {
                String shortPmic = c.model.replace("Samsung ", "").replace("Qualcomm ", "").replace("MediaTek ", "").replace(" Main PMIC", "").trim();
                String comm = c.details.contains("•") ? c.details.substring(c.details.indexOf('•') + 1).trim() : "Bus PMIC";
                out.put("dvfs_pmic", new TelemetrySnapshot.ChipInfo("Régulateur CPU (Buck)",
                        shortPmic + " Buck DVFS", "Régulateur CPU intégré • " + comm));
                return;
            }
        }
    }

    private static boolean existsNoFollow(String path) {
        try {
            return java.nio.file.Files.exists(java.nio.file.Paths.get(path), java.nio.file.LinkOption.NOFOLLOW_LINKS);
        } catch (Throwable t) {
            return new File(path).exists();
        }
    }

    private void scanLocalBus(Map<String, TelemetrySnapshot.ChipInfo> out, String dirPath, String busTag) {
        File[] drvs = new File(dirPath).listFiles();
        if (drvs == null) {
            // Android 10+ SELinux blocks dir { read } (readdir) on /sys/bus/*/drivers for untrusted_app,
            // while still permitting { search } + { getattr } on known paths! Probe bound/specific drivers cleanly.
            probeKnownDriversNoReaddir(out, dirPath, busTag);
            return;
        }
        boolean isI2c = "i2c".equals(busTag);
        for (File drv : drvs) {
            String dn = drv.getName();
            String low = dn.toLowerCase(Locale.US);
            boolean multiChild = low.equals("qcom-spmi-gpio") || low.equals("spmi-temp-alarm")
                    || low.equals("bcl_pmic5") || low.equals("qpnp-amoled-regulator")
                    || low.equals("rtc-pm8xxx") || low.equals("qcom-spmi-adc5");
            File[] children = drv.listFiles();
            if (children == null) continue;
            int emitted = 0;
            for (File ch : children) {
                String cn = ch.getName();
                if ("bind".equals(cn) || "unbind".equals(cn) || "uevent".equals(cn) || "module".equals(cn)) continue;
                if (isI2c && !cn.matches("\\d+-[0-9a-fA-F]{4}")) continue;
                String rp = "";
                try { rp = ch.getCanonicalPath(); } catch (Throwable ignored) {}
                classifyBoundDriver(out, busTag, dn, cn, rp);
                emitted++;
                if (!multiChild || emitted >= 8) break;
            }
        }
    }

    private void probeKnownDriversNoReaddir(Map<String, TelemetrySnapshot.ChipInfo> out, String dirPath, String busTag) {
        if ("i2c".equals(busTag)) {
            // First check bound power_supply symlinks (only exist when the physical IC actually probed!)
            String[] knownPsys = {
                    "s2mu106-charger", "s2mu106-fuelgauge", "s2mu106-usbpd",
                    "s2mu005-charger", "s2mu205-charger", "sm5714-charger",
                    "pca9468-mains", "max77759-charger", "maxfg", "gcpm",
                    "sgm4154x_charger", "sc27xx-fgu", "mt6360_chg", "mt6375-chg"
            };
            for (String psy : knownPsys) {
                if (existsNoFollow("/sys/class/power_supply/" + psy)) {
                    classifyChip(out, psy, "/sys/bus/i2c/drivers/" + psy, psy, "");
                }
            }
            // Probe exact board-specific I2C driver directories (requires only dir search + getattr)
            String[] knownI2c = {
                    "s2mpu08", "s2mpu09", "s2mpu10", "s2mpu11", "s2mpu12", "s2mpu13", "s2mpu14", "s2mpu15",
                    "s2mpb02-regulator", "s2mpb03-regulator",
                    "s2mpg10", "s2mpg11", "s2mpg12", "s2mpg13", "s2mpg14", "s2mpg15",
                    "s2mu106", "s2mu106-fuelgauge", "usbpd-s2mu106", "s2mu005", "s2mu205", "sm5714",
                    "s2dos05", "s2miw04",
                    "max77759-charger", "max77759chrg", "max77759tcpc", "max1720x", "pca9468", "p9412", "p9221",
                    "bq25980", "bq25890", "sc8551", "ln8000", "sgm4154x", "sy6970", "upm6910",
                    "rt9467", "rt1711h", "fusb302", "ptn5110", "cw2015", "cw2217",
                    "stwlc98", "stwlc88", "stwlc68", "cps4038", "nu1619",
                    "mt6360", "mt6375", "mt6359", "mt6363",
                    "fan53555", "syr827", "syr837", "ocp8137", "tps65132", "ktz8866", "lm3697"
            };
            for (String dn : knownI2c) {
                File d = new File(dirPath, dn);
                if (d.isDirectory()) {
                    classifyBoundDriver(out, "i2c", dn, "", "/sys/bus/i2c/drivers/" + dn);
                }
            }
        } else if ("plat".equals(busTag)) {
            // Check exact bound platform symlinks (<drv>/<drv>) first, then board-specific platform drivers
            String[] boundPlat = {
                    "s2mpu08-regulator", "s2mpu09-regulator", "s2mpu10-regulator", "s2mpu12-regulator",
                    "s2mpg10-regulator", "s2mpg12-regulator", "s2mpg14-regulator",
                    "s2mu106-charger", "sc27xx-regulator", "sc27xx-fgu", "sc27xx-typec", "sc2730-fast-charger",
                    "gpio_afc", "qti_battery_charger", "pmic_glink", "ucsi_glink", "rpmh-regulator"
            };
            for (String dn : boundPlat) {
                if (existsNoFollow(dirPath + "/" + dn + "/" + dn) || new File(dirPath, dn).isDirectory()) {
                    classifyBoundDriver(out, "plat", dn, dn, "/sys/devices/platform/" + dn);
                }
            }
            String[] dispPlat = {"exynos-dsim", "drmdsim", "mdss-dsi", "msm-dsi", "mtk_disp", "sprd-dpu"};
            for (String dn : dispPlat) {
                if (new File(dirPath, dn).isDirectory()) {
                    classifyBoundDriver(out, "plat", dn, dn, "/sys/devices/platform/" + dn);
                    break;
                }
            }
        }
    }

    private void classifyQualcommSpmiChild(Map<String, TelemetrySnapshot.ChipInfo> out, String drvName, String devName) {
        if (devName == null || !devName.contains("qcom,")) return;
        // Parse e.g. "c440000.qcom,spmi:qcom,pm8350b@3:qcom,amoled" -> chip="pm8350b", sid="3"
        String lowDev = devName.toLowerCase(Locale.US);
        int idx = lowDev.indexOf(":qcom,pm");
        if (idx < 0) idx = lowDev.indexOf(":qcom,smb");
        if (idx < 0) return;
        int start = idx + 6; // after ":qcom,"
        int at = lowDev.indexOf('@', start);
        if (at <= start) return;
        String chip = lowDev.substring(start, at);
        int colon = lowDev.indexOf(':', at + 1);
        String sidHex = (colon > at + 1 ? lowDev.substring(at + 1, colon) : lowDev.substring(at + 1)).toUpperCase(Locale.US);
        String sidBus = sidHex.length() == 1 ? ("SPMI 0-0" + sidHex) : ("SPMI 0-" + sidHex);
        String chipUp = chip.toUpperCase(Locale.US);
        String lowDrv = drvName.toLowerCase(Locale.US);

        if (lowDrv.contains("amoled") || lowDev.contains(":qcom,amoled")) {
            out.remove("disp_dsi");
            out.remove("disp_bl");
            out.put("disp_amoled_" + chip, new TelemetrySnapshot.ChipInfo(
                    "Convertisseur Boost (Écran)", "Qualcomm " + chipUp + " AMOLED Boost",
                    drvName + " • " + sidBus));
        }

        if (chip.startsWith("smb139")) {
            out.remove("cp_qcom");
            out.put("cp_" + chip, new TelemetrySnapshot.ChipInfo(
                    "Chargeur Direct / PPS", "Qualcomm " + chipUp + " Charge Pump (2:1)",
                    chip + " • " + sidBus));
        } else if (chip.startsWith("pmk")) {
            out.put("pmk_" + chip, new TelemetrySnapshot.ChipInfo(
                    "PMIC Contrôle (ADC/RTC)", "Qualcomm " + chipUp + " Control PMIC",
                    chip + " • " + sidBus));
        } else if (chip.startsWith("pmi") || chip.endsWith("b") || chip.endsWith("ba")) {
            // Qualcomm Charger PMIC family (PM8350B, PM8550B, PM7250B, PM7550BA, PMI8998): Buck + QBG Fuel Gauge + USB-C PD
            out.remove("chg_glink");
            out.put("chg_" + chip, new TelemetrySnapshot.ChipInfo(
                    "PMIC Chargeur (Buck)", "Qualcomm " + chipUp + " Charger PMIC",
                    chip + " • " + sidBus));
            out.remove("fg_glink");
            if (!hasRole(out, "Fuel Gauge (Jauge)")) {
                out.put("fg_" + chip, new TelemetrySnapshot.ChipInfo(
                        "Fuel Gauge (Jauge)", "Qualcomm " + chipUp + " QBG Fuel Gauge",
                        chip + " (QBG) • " + sidBus));
            }
            out.remove("tcpc_");
            out.remove("tcpc_ucsi");
            if (!hasRole(out, "Contrôleur USB-C / PD")) {
                out.put("tcpc_" + chip, new TelemetrySnapshot.ChipInfo(
                        "Contrôleur USB-C / PD", "Qualcomm " + chipUp + " USB-C / PD",
                        "ucsi_glink • " + sidBus));
            }
        } else if (chip.endsWith("c") || chip.endsWith("l") || chip.endsWith("vs") || chip.endsWith("ve")) {
            out.put("subpmic_" + chip, new TelemetrySnapshot.ChipInfo(
                    "PMIC Secondaire (Aux)", "Qualcomm " + chipUp + " Sub-PMIC",
                    chip + " • " + sidBus));
        } else if (chip.startsWith("pm")) {
            // Main Qualcomm SoC PMIC (PM7325, PM8350, PM8450, PM8550, PM8150, PM6150, PM6350)
            out.put("pmic_" + chip, new TelemetrySnapshot.ChipInfo(
                    "PMIC Principal", "Qualcomm " + chipUp + " Main PMIC",
                    chip + " • " + sidBus));
        }
    }

    private void classifyBoundDriver(Map<String, TelemetrySnapshot.ChipInfo> out,
                                     String busTag, String drvName, String devName, String realPath) {
        String low = drvName.toLowerCase(Locale.US);
        // Extract exact Qualcomm SPMI PMIC models (PM7325, PM8350B, PM8350C, PMK8350, PM8550, etc.) from bound child names!
        if (devName != null && (devName.contains(":qcom,pm") || devName.contains(":qcom,smb"))) {
            classifyQualcommSpmiChild(out, drvName, devName);
            if (low.equals("qcom-spmi-gpio") || low.equals("spmi-temp-alarm") || low.equals("bcl_pmic5")
                    || low.equals("rtc-pm8xxx") || low.equals("qcom-spmi-adc5") || low.contains("amoled")) {
                return;
            }
        }
        String bus = extractBusAddress(realPath != null && !realPath.isEmpty() ? realPath : devName);
        if (bus.isEmpty() && "i2c".equals(busTag)) bus = extractBusAddress(devName);
        String comm = !bus.isEmpty() ? bus : inferCommBus(drvName, realPath, busTag);
        String pmicId = getSysProp("ro.boot.pmic.chipid");
        String scTag = (!pmicId.isEmpty() && pmicId.matches("\\d{4}")) ? ("SC" + pmicId) : "SC27xx";

        // Ignore non-power MFD sub-devices (haptic motor, flash LEDs, MUIC switch, RTC, powermeter)
        if (AdbServer.hasAny(low, "haptic,leds,muic,powermeter,pmeter,-rtc,rtc-,vibrator,pwrkey,-key,-clk")) {
            return;
        }

        String role = null, key = null, model = null;
        if (low.contains("usbpd") || AdbServer.hasAny(low, "tcpc,fusb30,rt171,ptn51,tusb32,husb31,wusb38")) {
            role = "Contrôleur USB-C / PD";
            key = "tcpc_" + comm;
            model = prettifyChipName(drvName, "tcpc");
            out.remove("tcpc_");
        } else if (low.contains("sc27xx-typec")) {
            role = "Contrôleur USB-C / PD";
            key = "tcpc_sc27";
            model = "Unisoc " + scTag + " USB-C / PD";
            out.remove("tcpc_");
        } else if (low.contains("sc27xx-fgu")) {
            role = "Fuel Gauge (Jauge)";
            key = "fg_sc27";
            model = "Unisoc " + scTag + " Fuel Gauge (FGU)";
        } else if (low.contains("fuelgauge") || low.contains("fuel-gauge")
                || AdbServer.hasAny(low, "max170,max172,max173,bq27,cw201,cw221,lc709,stc31,sm560,s2mg,mtk-gauge")) {
            role = "Fuel Gauge (Jauge)";
            key = "fg_" + comm;
            model = prettifyChipName(drvName, "fg");
        } else if (AdbServer.hasAny(low, "pca946,bq259,sc855,sc856,sc857,ln800,nu210,rt975,hl713,upm672,smb139,s2asl")) {
            role = "Chargeur Direct / PPS";
            key = "cp_" + comm;
            model = prettifyChipName(drvName, "");
        } else if (AdbServer.hasAny(low, "sgm415,bq258,bq256,bq241,bq242,sy697,upm69,eta69,fan540,rt946,rt947,hl700,mp273,sc898,max77759chrg,max77759-charger,mt6360,mt6375,s2mu,sm5714")) {
            role = "PMIC Chargeur (Buck)";
            key = "chg_" + comm;
            model = prettifyChipName(drvName, "");
        } else if (AdbServer.hasAny(low, "p941,p922,p938,stwlc,cps40,nu16,mt572,s2miw")) {
            role = "Chargeur Sans-Fil (WLC)";
            key = "wlc_" + comm;
            model = prettifyChipName(drvName, "wireless");
        } else if (low.contains("gpio_afc") || low.contains("sc2730-fast-charger")) {
            role = "Charge Rapide (AFC)";
            key = "fast_" + (low.contains("afc") ? "afc" : "sc27");
            model = low.contains("afc") ? "Samsung AFC (Adaptive Fast Charge)" : ("Unisoc " + scTag + " Fast Charge");
        } else if (low.contains("sc27xx-regulator")) {
            role = "PMIC Principal";
            key = "pmic_sc27";
            model = "Unisoc " + scTag + " PMIC";
        } else if ((low.startsWith("s2mpu") || low.startsWith("s2mps")) && low.contains("regulator")) {
            role = "Régulateur CPU (Buck)";
            key = "dvfs_" + comm;
            String chipTag = drvName.substring(0, Math.min(7, drvName.length())).toUpperCase(Locale.US);
            model = "Samsung " + chipTag + " Buck DVFS";
        } else if (low.equals("s2mpg10") || low.equals("s2mpg12") || low.equals("s2mpg14")
                || AdbServer.hasAny(low, "s2mpu,s2mps,pm8550,pm8450,pm8350,pmk8350,mt6359,mt6363")) {
            role = "PMIC Principal";
            key = "pmic_" + comm;
            model = prettifyChipName(drvName, "");
        } else if (low.contains("s2mpb")) {
            role = "PMIC Secondaire (Aux)";
            key = "subpmic_" + comm;
            model = prettifyChipName(drvName, "");
        } else if ((low.contains("cpudvfs") && low.contains("dcdc"))
                || AdbServer.hasAny(low, "fan535,syr82,syr83,s2mpg10-regulator,s2mpg12-regulator,s2mpg14-regulator,rpmh-regulator")) {
            role = "Régulateur CPU (Buck)";
            key = "dvfs_" + comm;
            if (low.contains("cpudvfs")) model = "Buck DC-DC CPU (DVFS)";
            else if (low.contains("s2mpg")) model = "Samsung " + drvName.substring(0, Math.min(7, drvName.length())).toUpperCase(Locale.US) + " Buck DVFS";
            else if (low.contains("rpmh")) model = "Qualcomm RPMh Buck DVFS";
            else model = prettifyChipName(drvName, "");
        } else if (low.equals("s2mpg11") || low.equals("s2mpg13") || low.equals("s2mpg15")
                || AdbServer.hasAny(low, "ocp813,tps651,sm5109,rt4801,ktz886,lm369,lm362,s2dos05,oledb,wled,max77826")) {
            role = "Convertisseur Boost (Écran)";
            key = "disp_" + comm;
            model = prettifyChipName(drvName, "");
        } else if (low.equals("qti_battery_charger") || low.equals("pmic_glink")) {
            if (!hasRole(out, "PMIC Chargeur (Buck)")) {
                out.put("chg_glink", new TelemetrySnapshot.ChipInfo("PMIC Chargeur (Buck)",
                        "Qualcomm PMIC GLINK Charger", drvName + " • Bus GLINK / SPMI"));
            }
            if (!hasRole(out, "Fuel Gauge (Jauge)")) {
                out.put("fg_glink", new TelemetrySnapshot.ChipInfo("Fuel Gauge (Jauge)",
                        "Qualcomm QBG Fuel Gauge", "qti_battery_charger • Bus GLINK / SPMI"));
            }
            return;
        } else if (low.equals("ucsi_glink")) {
            role = "Contrôleur USB-C / PD";
            key = "tcpc_ucsi";
            model = "Qualcomm UCSI USB-C / PD";
            comm = "Bus GLINK / SPMI";
        } else if (AdbServer.hasAny(low, "exynos-dsim,drmdsim,mdss-dsi,msm-dsi,mtk_disp,sprd-dpu")) {
            role = "Convertisseur Boost (Écran)";
            key = "disp_dsi";
            model = low.contains("exynos") || low.contains("drmdsim") ? "Contrôleur OLED MIPI-DSI" : "Contrôleur Écran MIPI-DSI";
        } else {
            return;
        }

        // Skip duplicate role if already discovered via /sys/class/power_supply with richer info
        if (hasRole(out, role) && !out.containsKey(key)) return;
        String detail = comm.isEmpty() ? drvName : (drvName + " • " + comm);
        out.put(key, new TelemetrySnapshot.ChipInfo(role, model, detail));
    }

    private static boolean hasRole(Map<String, TelemetrySnapshot.ChipInfo> map, String role) {
        for (TelemetrySnapshot.ChipInfo c : map.values()) {
            if (role.equals(c.role)) return true;
        }
        return false;
    }

    private static String getSysProp(String key) {
        try {
            Class<?> sp = Class.forName("android.os.SystemProperties");
            String v = (String) sp.getMethod("get", String.class, String.class).invoke(null, key, "");
            return v == null ? "" : v.trim();
        } catch (Throwable t) {
            return "";
        }
    }

    private String buildSocModelName() {
        String chipName = getSysProp("ro.hardware.chipname");
        String chipId = getSysProp("ro.boot.auto.chipid");
        if (Build.VERSION.SDK_INT >= 31) {
            String m = Build.SOC_MANUFACTURER;
            String s = Build.SOC_MODEL;
            if (s != null && !s.isEmpty() && !"unknown".equalsIgnoreCase(s)) {
                String base;
                if ("Spreadtrum".equalsIgnoreCase(m) || chipName.toLowerCase(Locale.US).startsWith("unisoc")) {
                    base = "Unisoc Tiger " + s;
                } else if ("QTI".equalsIgnoreCase(m) || "Qualcomm".equalsIgnoreCase(m)) {
                    base = s.toUpperCase(Locale.US).startsWith("SM") ? ("Qualcomm Snapdragon (" + s + ")") : ("Qualcomm " + s);
                } else if (m != null && !m.isEmpty() && !"unknown".equalsIgnoreCase(m)
                        && !s.toLowerCase(Locale.US).contains(m.toLowerCase(Locale.US))) {
                    base = m + " " + s;
                } else {
                    base = s;
                }
                if (!chipId.isEmpty() && !base.contains(chipId)) return base + " (" + chipId + ")";
                return base;
            }
        }
        if (!chipName.isEmpty()) {
            String lowChip = chipName.toLowerCase(Locale.US);
            if (lowChip.startsWith("exynos") && chipName.length() > 6) {
                return "Samsung Exynos " + chipName.substring(6).replace('_', ' ').trim();
            }
            return chipName.replace('_', ' ');
        }
        String hwLow = Build.HARDWARE != null ? Build.HARDWARE.toLowerCase(Locale.US) : "";
        if (hwLow.startsWith("samsungexynos") && Build.HARDWARE.length() > 13) {
            return "Samsung Exynos " + Build.HARDWARE.substring(13);
        }
        if (hwLow.startsWith("exynos") && Build.HARDWARE.length() > 6) {
            return "Samsung Exynos " + Build.HARDWARE.substring(6);
        }
        if (cachedSocString != null && !cachedSocString.trim().isEmpty()) {
            String cs = cachedSocString.trim().replaceAll("\\s+", " ");
            String csLow = cs.toLowerCase(Locale.US);
            if (csLow.startsWith("universal") && cs.length() > 9 && Character.isDigit(cs.charAt(9))) {
                return "Samsung Exynos " + cs.substring(9);
            }
            if (csLow.startsWith("exynos") && cs.length() > 6 && Character.isDigit(cs.charAt(6))) {
                return "Samsung Exynos " + cs.substring(6);
            }
            return cs;
        }
        return Build.HARDWARE + " / " + Build.BOARD;
    }

    private void detectReverseWireless(TelemetrySnapshot snap, Map<String, Map<String, String>> psyMap,
                                       Map<String, String> extra) {
        boolean active = false;
        boolean transferring = false;
        long vUv = 0L, iUa = 0L, pMw = 0L;

        // 1. Direct sysfs RTX signals from ADB/Root/Shizuku (Pixel P9221/P9412, Samsung PowerShare, Qualcomm, Xiaomi)
        if (extra != null) {
            long rtxVal = parseLong(extra.get("WLC_RTX"), 0);
            if (rtxVal > 0) {
                active = true;
                if (rtxVal >= 2) transferring = true;
            }
            long wcTxEn = parseLong(extra.get("BAT_wc_tx_en"), 0);
            if (wcTxEn > 0) active = true;
            if ("1".equals(extra.get("WLC_RTX_TILE"))) active = true;

            long rv = parseLong(extra.get("WLC_RTX_V"), 0);
            if (rv <= 0) rv = parseLong(extra.get("BAT_wc_tx_vout"), 0);
            if (rv > 0) vUv = normalizeVoltageUv(rv);

            long ri = parseLong(extra.get("WLC_RTX_I"), 0);
            if (ri <= 0) ri = parseLong(extra.get("BAT_wc_tx_iout"), 0);
            if (ri > 0) iUa = normalizeUnsignedCurrentUa(ri);

            long rp = parseLong(extra.get("WLC_RTX_P"), 0);
            if (rp > 0) pMw = rp > 50_000L ? (rp / 1000L) : rp;
        }

        // 2. Check wireless power_supply uevent attributes if readable
        if (psyMap != null) {
            Map<String, String> wlc = firstPresent(psyMap, "wireless", "wlc");
            if (wlc != null) {
                if ("1".equals(wlc.get("POWER_SUPPLY_REVERSE_CHG_MODE"))
                        || "1".equals(wlc.get("POWER_SUPPLY_TX_MODE"))
                        || "1".equals(wlc.get("POWER_SUPPLY_RTX"))) {
                    active = true;
                }
                if (active) {
                    if (vUv <= 0) vUv = normalizeVoltageUv(parseLong(wlc.get("POWER_SUPPLY_VOLTAGE_NOW"), 0));
                    if (iUa <= 0) iUa = normalizeUnsignedCurrentUa(parseLong(wlc.get("POWER_SUPPLY_CURRENT_NOW"), 0));
                }
            }
        }

        // 3. Direct ASM sysfs & Samsung System Settings fallback (works in zero-privilege STD API too!)
        if (!active) {
            long tx = NativeCore.readSysfsLong("/sys/class/power_supply/battery/wc_tx_en");
            if (tx == NativeCore.SYSFS_ERR || tx <= 0) tx = NativeCore.readSysfsLong("/sys/class/power_supply/wireless/rtx");
            if (tx == NativeCore.SYSFS_ERR || tx <= 0) tx = NativeCore.readSysfsLong("/sys/class/qcom-battery/wls_tx_en");
            if (tx != NativeCore.SYSFS_ERR && tx > 0) {
                active = true;
                if (tx >= 2) transferring = true;
                long tv = NativeCore.readSysfsLong("/sys/class/power_supply/battery/wc_tx_vout");
                long ti = NativeCore.readSysfsLong("/sys/class/power_supply/battery/wc_tx_iout");
                if (tv != NativeCore.SYSFS_ERR && tv > 0) vUv = normalizeVoltageUv(tv);
                if (ti != NativeCore.SYSFS_ERR && ti > 0) iUa = normalizeUnsignedCurrentUa(ti);
            }
        }
        if (!active) {
            try {
                int samTx = android.provider.Settings.System.getInt(appCtx.getContentResolver(), "wireless_power_sharing", 0);
                if (samTx == 1) active = true;
            } catch (Throwable ignored) {}
        }

        // Cannot simultaneously receive Qi wireless power and transmit reverse Qi on the same coil
        boolean receivingWlc = snap.plugged && ((snap.pluggedType & BatteryManager.BATTERY_PLUGGED_WIRELESS) != 0);
        if (receivingWlc) active = false;

        snap.rtxActive = active;
        if (!active) return;

        snap.vRtxUv = vUv;
        snap.iRtxUa = iUa;
        if (pMw <= 0 && vUv > 1_000_000L && iUa > 10_000L) {
            pMw = (vUv / 1000L) * (iUa / 1000L) / 1000L;
        }
        if (pMw > 0) {
            snap.pRtxMw = pMw;
            snap.rtxMeasured = true;
            snap.rtxTransferring = pMw >= 250L;
        } else {
            snap.rtxTransferring = transferring;
        }
    }

    private void reconcileReverseWireless(TelemetrySnapshot snap, long modelSysMw, int hwBlPct, String cpuStat) {
        long baseSysMw = Math.max(250L, modelSysMw);
        if (snap.rtxMeasured && snap.pRtxMw > 0) {
            // Hardware measured TX output power -> subtract boost input (~pRtxMw / 0.82) from total drain
            long rtxDrawMw = (snap.pRtxMw * 100L + 41L) / 82L;
            if (!snap.plugged && snap.pBatOutMw > rtxDrawMw + 100L) {
                snap.pSysMw = snap.pBatOutMw - rtxDrawMw;
                snap.pSysEstimated = true;
                snap.subsystems = subsystemEstimator.estimate(snap.vBatUv, snap.pSysMw, false, hwBlPct, cpuStat);
            } else if (snap.plugged && snap.pSysMw > rtxDrawMw + 150L) {
                snap.pSysMw = snap.pSysMw - rtxDrawMw;
                snap.pSysEstimated = true;
            }
            return;
        }

        // Physics-based estimation when wireless IC sysfs is SELinux-blocked (e.g. Pixel 6 Pro in ADB mode):
        // Unplugged: total battery drain P_bat_out = P_sys (phone) + P_rtx_draw (Qi TX coil + boost)
        if (!snap.plugged && snap.pBatOutMw > 0) {
            long excessMw = snap.pBatOutMw - baseSysMw;
            if (excessMw >= 350L) {
                snap.pRtxMw = excessMw;
                snap.rtxTransferring = true;
                snap.pSysMw = Math.max(150L, snap.pBatOutMw - excessMw);
                snap.pSysEstimated = true;
            } else {
                // Reverse Qi armed & waiting for a device on the back coil (low standby ping draw)
                snap.pRtxMw = Math.max(0L, excessMw);
                snap.rtxTransferring = false;
                snap.pSysMw = snap.pBatOutMw;
                snap.pSysEstimated = false;
            }
        } else if (snap.plugged && snap.pSysMw > baseSysMw + 450L) {
            // Simultaneous wired USB charging + Reverse Qi TX (supported on Pixel Battery Share!)
            long excessMw = snap.pSysMw - baseSysMw;
            snap.pRtxMw = excessMw;
            snap.rtxTransferring = true;
            snap.pSysMw = baseSysMw;
            snap.pSysEstimated = true;
        }
    }

    private void computeChargeRateAndEta(TelemetrySnapshot snap) {
        long capUah = snap.chargeFullUah > 0 ? snap.chargeFullUah
                : (snap.chargeDesignUah > 0 ? snap.chargeDesignUah : 0);
        if (capUah <= 0 && snap.chargeCounterUah > 0 && snap.socPercent >= 10) {
            capUah = (snap.chargeCounterUah * 100L) / snap.socPercent;
        }
        if (capUah > 0 && Math.abs(snap.iBatUa) > 10_000L) {
            // Rate in %/hour = (iBatUa / capUah) * 100
            snap.chargeRatePctPerHr = (float) ((snap.iBatUa * 100.0) / capUah);
            if (snap.iBatUa > 50_000L && snap.socPercent < 100) {
                long remUah = (capUah * (100 - snap.socPercent)) / 100L;
                snap.etaMinutes = (int) Math.max(1, (remUah * 60L) / snap.iBatUa);
            } else if (snap.iBatUa < -50_000L && snap.socPercent > 0) {
                long remUah = (capUah * snap.socPercent) / 100L;
                snap.etaMinutes = (int) Math.max(1, (remUah * 60L) / (-snap.iBatUa));
            }
        } else {
            // Time-based fallback
            if (rateStartSoc < 0) {
                rateStartSoc = snap.socPercent;
                rateStartMs = snap.timestampMs;
            } else {
                long dt = snap.timestampMs - rateStartMs;
                if (dt > 60_000L && snap.socPercent != rateStartSoc) {
                    snap.chargeRatePctPerHr = ((snap.socPercent - rateStartSoc) * 3_600_000f) / dt;
                }
            }
        }
    }

    // ---- Helpers ----

    private static int parseBacklightPct(Map<String, String> extra) {
        if (extra == null) return -1;
        String bl = extra.get("BL");
        if (bl != null && bl.contains("|")) {
            int p = bl.indexOf('|');
            long cur = parseLong(bl.substring(0, p), -1);
            long max = parseLong(bl.substring(p + 1), -1);
            if (cur >= 0 && max > 0) {
                return (int) Math.max(0L, Math.min(100L, (cur * 100L + max / 2L) / max));
            }
        }
        String disp = extra.get("BL_DISP");
        if (disp != null && !disp.isEmpty()) {
            try {
                float f = Float.parseFloat(disp.trim());
                if (f >= 0f && f <= 1.05f) return Math.max(0, Math.min(100, Math.round(f * 100f)));
            } catch (Throwable ignored) {}
        }
        return -1;
    }

    private void parseGpuMetrics(TelemetrySnapshot snap, Map<String, String> extra) {
        if (extra == null) return;
        String gm = extra.get("GPU_M");
        if (gm != null && !gm.isEmpty()) {
            String[] p = gm.split("\\|", -1);
            if (p.length >= 1) snap.gpuCurMhz = (int) parseLong(p[0], 0);
            int maxMhz = p.length >= 2 ? (int) parseLong(p[1], 0) : 0;
            if (p.length >= 3 && !p[2].trim().isEmpty()) {
                snap.gpuLoadPct = (int) parseLong(p[2].replace("%", "").trim(), -1);
                snap.gpuLoadEstimated = false;
            } else if (snap.gpuCurMhz > 0 && maxMhz > 0) {
                snap.gpuLoadPct = Math.max(0, Math.min(100, (snap.gpuCurMhz * 100) / maxMhz));
                snap.gpuLoadEstimated = true;
            }
            return;
        }
        // Qualcomm KGSL gpubusy ("<busy> <total>|<max_gpuclk>") when clock_mhz is SELinux-blocked!
        String kb = extra.get("GPU_KGSL_BUSY");
        if (kb != null && !kb.isEmpty()) {
            String[] p = kb.split("\\|", -1);
            String[] bt = p[0].trim().split("\\s+");
            if (bt.length >= 2) {
                long busy = parseLong(bt[0], -1);
                long total = parseLong(bt[1], -1);
                if (busy >= 0 && total > 0) {
                    snap.gpuLoadPct = (int) Math.max(0L, Math.min(100L, (busy * 100L + total / 2L) / total));
                    snap.gpuLoadEstimated = false;
                } else if (busy == 0 && total == 0) {
                    snap.gpuLoadPct = 0;
                    snap.gpuLoadEstimated = false;
                }
            }
            return;
        }
        String gh = extra.get("GPU_H");
        long curHz = 0, maxHz = 0, minHz = 0;
        if (gh != null && !gh.isEmpty()) {
            String[] p = gh.split("\\|", -1);
            curHz = p.length >= 1 ? parseLong(p[0], 0) : 0;
            maxHz = p.length >= 2 ? parseLong(p[1], 0) : 0;
            minHz = p.length >= 4 ? parseLong(p[3], 0) : 0;
            if (curHz > 0) snap.gpuCurMhz = toGpuMhz(curHz);
            if (p.length >= 3 && !p[2].trim().isEmpty()) {
                snap.gpuLoadPct = (int) Math.max(0L, Math.min(100L, parseLong(p[2].replace("%", "").trim(), -1)));
                snap.gpuLoadEstimated = false;
            }
        }
        // MediaTek GED hardware GPU utilization ("<busy> <block> <idle>")
        if (snap.gpuLoadPct < 0) {
            String ged = extra.get("GPU_GED");
            if (ged != null && !ged.isEmpty()) {
                String[] gp = ged.trim().split("\\s+");
                if (gp.length >= 1) {
                    int b = (int) parseLong(gp[0], -1);
                    if (b >= 0 && b <= 100) {
                        snap.gpuLoadPct = b;
                        snap.gpuLoadEstimated = false;
                    }
                }
            }
        }
        // Smooth time-weighted devfreq trans_stat / time_in_state delta (eliminates binary 0%-100% jumping!)
        if (snap.gpuLoadPct < 0) {
            String ts = extra.get("GPU_TS");
            if (ts != null && !ts.isEmpty()) {
                long dTimeSum = 0L;
                long dFreqTime = 0L;
                long tsMin = Long.MAX_VALUE;
                long tsMax = 0L;
                String[] entries = ts.split(",");
                for (String ent : entries) {
                    int col = ent.indexOf(':');
                    if (col <= 0) continue;
                    long f = parseLong(ent.substring(0, col), 0);
                    long t = parseLong(ent.substring(col + 1), -1);
                    if (f <= 0 || t < 0) continue;
                    if (f < tsMin) tsMin = f;
                    if (f > tsMax) tsMax = f;
                    Long prevT = prevGpuTransMs.put(f, t);
                    if (prevT != null && t >= prevT) {
                        long dt = t - prevT;
                        if (dt > 0) {
                            dTimeSum += dt;
                            dFreqTime += (f / 1000L) * dt; // scale by 1000 to avoid overflow
                        }
                    }
                }
                long lo = minHz > 0 ? minHz : (tsMin < Long.MAX_VALUE ? tsMin : 0L);
                long hi = maxHz > 0 ? maxHz : tsMax;
                if (dTimeSum > 0 && hi > lo && lo > 0) {
                    long avgK = dFreqTime / dTimeSum;
                    long loK = lo / 1000L;
                    long hiK = hi / 1000L;
                    int dutyPct = (int) Math.max(0L, Math.min(100L, ((avgK - loK) * 100L + (hiK - loK) / 2L) / (hiK - loK)));
                    snap.gpuLoadPct = dutyPct;
                    snap.gpuLoadEstimated = true;
                    // Reflect the real time-averaged clock during the tick so MHz matches load smoothly!
                    int avgMhz = toGpuMhz(avgK * 1000L);
                    if (avgMhz > 0) snap.gpuCurMhz = avgMhz;
                    prevGpuLoadEma = dutyPct;
                    return;
                }
            }
        }
        // Fallback: instantaneous min..max normalized scaling with EMA smoothing (including Pixel PowerStats GPU-DVFS range!)
        String gr = extra.get("GPU_RANGE");
        if (gr != null && !gr.isEmpty() && cachedGpuMaxMhz <= 0) {
            String[] gp = gr.split("\\|", -1);
            if (gp.length >= 2) {
                int mn = (int) parseLong(gp[0], 0);
                int mx = (int) parseLong(gp[1], 0);
                if (mn > 0 && mx > mn) {
                    cachedGpuMinMhz = mn;
                    cachedGpuMaxMhz = mx;
                }
            }
        }
        if (snap.gpuLoadPct < 0 && maxHz <= 0 && cachedGpuMaxMhz > cachedGpuMinMhz && cachedGpuMinMhz > 0 && snap.gpuCurMhz > 0) {
            minHz = cachedGpuMinMhz;
            maxHz = cachedGpuMaxMhz;
            curHz = snap.gpuCurMhz;
        }
        if (snap.gpuLoadPct < 0 && curHz > 0 && maxHz > minHz && minHz > 0) {
            int inst = (int) Math.max(0L, Math.min(100L, ((curHz - minHz) * 100L) / (maxHz - minHz)));
            int sm = (prevGpuLoadEma >= 0) ? ((prevGpuLoadEma * 2 + inst + 1) / 3) : inst;
            prevGpuLoadEma = sm;
            snap.gpuLoadPct = sm;
            snap.gpuLoadEstimated = true;
        } else if (snap.gpuLoadPct < 0 && curHz > 0 && maxHz > 0) {
            int inst = (int) Math.max(0L, Math.min(100L, (curHz * 100L) / maxHz));
            int sm = (prevGpuLoadEma >= 0) ? ((prevGpuLoadEma * 2 + inst + 1) / 3) : inst;
            prevGpuLoadEma = sm;
            snap.gpuLoadPct = sm;
            snap.gpuLoadEstimated = true;
        }
    }

    private static int toGpuMhz(long raw) {
        if (raw <= 0) return 0;
        if (raw > 10_000_000L) return (int) ((raw + 500_000L) / 1_000_000L); // Hz -> MHz
        if (raw > 10_000L) return (int) ((raw + 500L) / 1000L);             // kHz -> MHz
        return (int) raw;                                                   // already MHz
    }

    private static long normalizeVoltageUv(long raw) {
        if (raw <= 0) return 0;
        if (raw < 100_000L) return raw * 1000L; // mV -> uV
        return raw;
    }

    private static long normalizeUnsignedCurrentUa(long raw) {
        long abs = Math.abs(raw);
        if (abs > 0 && abs < 15_000L) return abs * 1000L; // mA -> uA
        return abs;
    }

    private long normalizeCurrentUa(long raw, long rawAvg, int status, int plugged, int socPct,
                                    boolean fromSysfs, long vBatUv, long vOcvUv) {
        long abs = Math.abs(raw);
        long absAvg = Math.abs(rawAvg);
        if (abs >= 15_000L || absAvg >= 15_000L) {
            batteryUsesMicroAmps = true;
        } else if (!batteryUsesMicroAmps && abs >= 80L && abs <= 6_000L) {
            // NEVER scale tiny trickle/idle µA readings at FULL (100%) / NOT_CHARGING into bogus multi-amp draws!
            // Only scale legacy mA-reporting HALs during unmistakable active discharge or mid-SoC charging.
            boolean activeDisch = (status == BatteryManager.BATTERY_STATUS_DISCHARGING && plugged == 0 && abs <= 4_500L);
            boolean activeMidChg = (status == BatteryManager.BATTERY_STATUS_CHARGING && plugged != 0
                    && socPct < 90 && abs >= 150L && absAvg >= 100L && absAvg <= 6_000L);
            if (activeDisch || activeMidChg) {
                raw = raw * 1000L;
                abs = Math.abs(raw);
            }
        }
        // Auto-detect sign convention INDEPENDENTLY for Android BatteryManager API vs Linux sysfs!
        // (On Google Pixel / Tensor, BatteryManager and sysfs power_supply/battery/current_now have OPPOSITE signs!)
        if (status == BatteryManager.BATTERY_STATUS_DISCHARGING && plugged == 0 && abs >= 40_000L) {
            boolean inv = (raw > 0);
            if (fromSysfs) sysfsSignInverted = inv;
            else apiSignInverted = inv;
        } else if (status == BatteryManager.BATTERY_STATUS_CHARGING && plugged != 0 && abs >= 200_000L) {
            // Unambiguous physical charging proof: V_bat strictly above V_OCV (+40mV) or heavy fast-charge current (>=1.2A)
            boolean physicallyCharging = (vOcvUv > 2_500_000L && vBatUv > vOcvUv + 40_000L) || abs >= 1_200_000L;
            if (physicallyCharging) {
                boolean inv = (raw < 0);
                if (fromSysfs) sysfsSignInverted = inv;
                else apiSignInverted = inv;
            }
        }
        boolean inverted = fromSysfs ? sysfsSignInverted : apiSignInverted;
        if (inverted) raw = -raw;
        if (status == BatteryManager.BATTERY_STATUS_DISCHARGING && plugged == 0) {
            return -abs;
        }
        return raw;
    }

    private static Map<String, String> firstPresent(Map<String, Map<String, String>> map, String... keys) {
        for (String k : keys) {
            Map<String, String> m = map.get(k);
            if (m != null) return m;
        }
        return null;
    }

    private static Map<String, String> firstOnline(Map<String, Map<String, String>> map, String... keys) {
        for (String k : keys) {
            Map<String, String> m = map.get(k);
            if (m != null && "1".equals(m.get("POWER_SUPPLY_ONLINE"))) return m;
        }
        return null;
    }

    private static String extractBracketed(String s) {
        if (s == null) return "";
        int a = s.indexOf('[');
        int b = s.indexOf(']', a + 1);
        if (a >= 0 && b > a) return s.substring(a + 1, b).trim();
        return s.trim();
    }

    private static String extractBusAddress(String path) {
        if (path == null || path.isEmpty()) return "";
        String[] segs = path.split("/");
        for (String seg : segs) {
            if (seg.matches("\\d+-[0-9a-fA-F]{4}")) {
                int dash = seg.indexOf('-');
                String bus = seg.substring(0, dash);
                String addr = seg.substring(dash + 1).replaceFirst("^0+", "");
                if (addr.isEmpty()) addr = "0";
                return "I2C-" + bus + " @ 0x" + addr.toUpperCase(Locale.US);
            }
        }
        for (String seg : segs) {
            if (seg.matches("spi\\d+\\.\\d+")) {
                return "SPI-" + seg.substring(3);
            }
        }
        String low = path.toLowerCase(Locale.US);
        if (low.contains("spmi")) {
            for (String seg : segs) {
                if (seg.matches("\\d+-[0-9a-fA-F]{2}")) {
                    return "SPMI " + seg.toUpperCase(Locale.US);
                }
            }
            return "Bus SPMI";
        }
        if (low.contains("pmic_wrap") || low.contains("pmif")) return "Bus PMIF / SPI";
        if (low.contains("acpm")) return "Bus ACPM (IPC)";
        if (low.contains("hsi2c") || low.contains(".i2c")) return "Bus I2C";
        if (low.contains(".spi")) return "Bus SPI";
        return "";
    }

    private static String inferCommBus(String drvName, String realPath, String busTag) {
        String low = (drvName == null ? "" : drvName.toLowerCase(Locale.US));
        String rp = (realPath == null ? "" : realPath.toLowerCase(Locale.US));
        if (low.contains("gpio") || low.equals("afc") || rp.endsWith("/afc")) return "GPIO (D+/D−)";
        if (low.contains("sc27") || rp.contains("spi")) return "Bus SPI";
        if (low.contains("pm8") || low.contains("smb") || rp.contains("spmi")) return "Bus SPMI";
        if (low.contains("mt63") || rp.contains("pmif")) return "Bus PMIF / SPI";
        if ("i2c".equals(busTag) || rp.contains("/i2c/")) return "Bus I2C";
        if (rp.contains("platform/")) return "Bus Platform (MMIO)";
        return "Bus Interne";
    }

    private static String extractCompatible(String modalias) {
        if (modalias == null || modalias.isEmpty()) return "";
        int c = modalias.lastIndexOf('C');
        if (modalias.startsWith("of:") && c >= 0 && c + 1 < modalias.length()) {
            return modalias.substring(c + 1).trim();
        }
        return modalias;
    }

    private static void applyReconstructedPower(TelemetrySnapshot snap, long pBuckOut, long pSys,
                                                long effPct, boolean capToNegMax) {
        long pBatPos = Math.max(0L, snap.pBatMw);
        long estIn = (pBuckOut * 100L + effPct / 2L) / effPct;
        if (capToNegMax && snap.vInMaxUv > 0 && snap.iInMaxUa > 0) {
            long maxNegMw = (snap.vInMaxUv / 1000L) * (snap.iInMaxUa / 1000L) / 1000L;
            if (maxNegMw > 500L && estIn > maxNegMw) estIn = maxNegMw;
        }
        snap.pSysMw = pSys;
        snap.pSysEstimated = true;
        if (estIn > 0) {
            snap.pInMw = estIn;
            snap.pInEstimated = true;
            snap.pChgMw = pBuckOut;
            snap.pLossMw = Math.max(0L, estIn - pBuckOut);
            snap.effPmicPermille = effPct * 10L;
            snap.effGlobalPermille = (pBatPos > 20L)
                    ? Math.min(1000L, (pBatPos * 1000L + estIn / 2L) / estIn) : 0L;
            if (snap.vInUv > 0) snap.iInUa = (estIn * 1_000_000_000L) / snap.vInUv;
        }
    }

    private static boolean isPumpPsy(String name) {
        return AdbServer.hasAny(name.toLowerCase(Locale.US), PUMP_CSV);
    }

    private static String prettifyChipName(String raw, String psyName) {
        String low = raw.toLowerCase(Locale.US);
        if (low.contains("max77759") && psyName.contains("fg")) return "Maxim MAX77759 Fuel Gauge";
        int p = 0, len = CHIP_CSV.length();
        while (p < len) {
            int bar = CHIP_CSV.indexOf('|', p);
            int nl = CHIP_CSV.indexOf('\n', bar + 1);
            if (nl < 0) nl = len;
            if (low.contains(CHIP_CSV.substring(p, bar))) return CHIP_CSV.substring(bar + 1, nl);
            p = nl + 1;
        }
        String up = raw.toUpperCase(Locale.US);
        if (low.contains("stwlc")) return "STMicro " + up + " (Qi)";
        if (low.contains("cps40")) return "ConvenientPower " + up + " (Qi)";
        if (low.contains("nu16")) return "NuVolta " + up + " (Qi)";
        if (low.contains("sc962")) return "Southchip " + up + " (Qi)";
        if (low.contains("mt572") || low.contains("mt578")) return "Maxic " + up + " (Qi)";
        if (low.contains("bq51")) return "TI " + up + " (Qi)";
        if (low.contains("s2miw") || low.equals("mfc")) return "Samsung " + up + " (Qi)";
        if (low.contains("wireless") || psyName.contains("wireless")) return "Contrôleur Qi Sans-fil";
        return raw.replace(',', ' ').replace('_', ' ').replace('-', ' ').trim().toUpperCase(Locale.US);
    }

    private static String prettifyProtocol(String raw) {
        String u = raw.toUpperCase(Locale.US).replace("POWER_SUPPLY_", "");
        if (u.contains("PD_PPS") || u.equals("PPS")) return "USB PD PPS";
        if (u.contains("USB_PD") || u.equals("PD")) return "USB Power Delivery";
        if (u.contains("HVDCP_3P5")) return "Quick Charge 4 / 3.5";
        if (u.contains("HVDCP_3")) return "Quick Charge 3.0";
        if (u.contains("HVDCP")) return "Quick Charge 2.0 (HVDCP)";
        if (u.contains("DCP")) return "USB DCP (BC 1.2)";
        if (u.contains("CDP")) return "USB CDP (Data + Charge)";
        if (u.contains("SDP")) return I18n.t("USB SDP (Port PC)", "USB SDP (PC Port)");
        if (u.equals("C")) return "USB Type-C";
        if (u.contains("WIRELESS") || u.contains("WLC")) return I18n.t("Sans-fil (Qi)", "Wireless (Qi)");
        return raw;
    }

    private static String mapStatus(int s) {
        switch (s) {
            case BatteryManager.BATTERY_STATUS_CHARGING: return I18n.t("En charge", "Charging");
            case BatteryManager.BATTERY_STATUS_DISCHARGING: return I18n.t("Sur batterie", "On battery");
            case BatteryManager.BATTERY_STATUS_FULL: return I18n.t("Chargée", "Full");
            case BatteryManager.BATTERY_STATUS_NOT_CHARGING: return I18n.t("En pause", "Paused");
            default: return I18n.t("Inconnu", "Unknown");
        }
    }

    private static String translateStatus(String s) {
        if ("Charging".equalsIgnoreCase(s)) return I18n.t("En charge", "Charging");
        if ("Discharging".equalsIgnoreCase(s)) return I18n.t("Sur batterie", "On battery");
        if ("Full".equalsIgnoreCase(s)) return I18n.t("Chargée", "Full");
        if ("Not charging".equalsIgnoreCase(s)) return I18n.t("En pause", "Paused");
        return s;
    }

    private static String mapHealth(int h) {
        switch (h) {
            case BatteryManager.BATTERY_HEALTH_GOOD: return I18n.t("Bonne", "Good");
            case BatteryManager.BATTERY_HEALTH_OVERHEAT: return I18n.t("Surchauffe", "Overheat");
            case BatteryManager.BATTERY_HEALTH_COLD: return I18n.t("Froid", "Cold");
            case BatteryManager.BATTERY_HEALTH_OVER_VOLTAGE: return I18n.t("Surtension", "Overvoltage");
            case BatteryManager.BATTERY_HEALTH_DEAD: return I18n.t("Usée", "Dead");
            default: return I18n.t("Normale", "Normal");
        }
    }

    private static List<String> splitLines(String raw) {
        List<String> list = new ArrayList<>(96);
        int start = 0;
        int len = raw.length();
        for (int i = 0; i < len; i++) {
            if (raw.charAt(i) == '\n') {
                list.add(raw.substring(start, i));
                start = i + 1;
            }
        }
        if (start < len) list.add(raw.substring(start));
        return list;
    }

    private static long parseLong(String s, long def) {
        if (s == null || s.isEmpty()) return def;
        try { return Long.parseLong(s.trim()); } catch (Throwable t) { return def; }
    }

    private static void addUnique(List<String> list, String item) {
        if (item != null && !item.isEmpty() && !list.contains(item)) list.add(item);
    }
}
