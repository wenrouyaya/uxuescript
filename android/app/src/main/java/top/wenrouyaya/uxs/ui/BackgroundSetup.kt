package top.wenrouyaya.uxs.ui

import android.Manifest
import android.annotation.SuppressLint
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.widget.Toast
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import top.wenrouyaya.uxs.core.OemSettings
import top.wenrouyaya.uxs.core.logInfo
import top.wenrouyaya.uxs.core.logWarn

/**
 * Permission and settings helpers of 「后台保活」 (Android 1.0 (2)). Every call is guarded: a missing
 * settings page or a refused permission only means the app keeps working in the foreground.
 */
object BackgroundSetup {
    private const val PREFS = "uxs-background"
    private const val ASKED_NOTIFICATIONS = "askedNotifications"
    private const val ASKED_BATTERY = "askedBattery"
    private const val GUIDE_SHOWN = "guideShown"

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun flag(context: Context, key: String) = prefs(context).getBoolean(key, false)
    private fun setFlag(context: Context, key: String) = prefs(context).edit().putBoolean(key, true).apply()

    fun notificationsGranted(context: Context): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        } else {
            NotificationManagerCompat.from(context).areNotificationsEnabled()
        }
    } catch (_: Exception) {
        false
    }

    /** First run start only: whether to show the system notification-permission prompt now. */
    fun shouldAskNotifications(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return false
        if (notificationsGranted(context) || flag(context, ASKED_NOTIFICATIONS)) return false
        setFlag(context, ASKED_NOTIFICATIONS)
        return true
    }

    fun ignoringBatteryOptimizations(context: Context): Boolean = try {
        (context.getSystemService(Context.POWER_SERVICE) as PowerManager).isIgnoringBatteryOptimizations(context.packageName)
    } catch (_: Exception) {
        false
    }

    /** First run start only: the direct 「忽略电池优化」 system prompt (with a short explanation). */
    fun askBatteryOnce(context: Context) {
        if (ignoringBatteryOptimizations(context) || flag(context, ASKED_BATTERY)) return
        setFlag(context, ASKED_BATTERY)
        Toast.makeText(context, "为了锁屏或切到后台后课程继续运行，请允许 uXueScript 忽略电池优化", Toast.LENGTH_LONG).show()
        openBatteryPrompt(context)
    }

    @SuppressLint("BatteryLife")
    fun openBatteryPrompt(context: Context) {
        val direct = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:${context.packageName}"))
        if (start(context, direct)) return
        if (start(context, Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))) return
        openAppDetails(context)
    }

    /** The one-time guide is shown after the first run start (then only from 设置 › 运行). */
    fun takeGuide(context: Context): Boolean {
        if (flag(context, GUIDE_SHOWN)) return false
        setFlag(context, GUIDE_SHOWN)
        return true
    }

    /** OEM autostart / background page of this device, else the app-details page. */
    fun openOemSettings(context: Context) {
        for (target in OemSettings.candidates(Build.MANUFACTURER, Build.BRAND)) {
            val intent = Intent().setComponent(ComponentName(target.pkg, target.cls))
                .putExtra("package_name", context.packageName)
                .putExtra("package_label", "uXueScript")
            if (start(context, intent)) {
                logInfo("[keepalive] 已打开系统后台管理页面：${target.pkg}")
                return
            }
        }
        openAppDetails(context)
    }

    fun openNotificationSettings(context: Context) {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}"))
        }
        if (!start(context, intent)) openAppDetails(context)
    }

    fun openAppDetails(context: Context) {
        if (!start(context, Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}")))) {
            logWarn("[keepalive] 无法打开系统设置页面")
        }
    }

    private fun start(context: Context, intent: Intent): Boolean = try {
        if (context !is android.app.Activity) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
        true
    } catch (_: Exception) {
        false
    }
}
