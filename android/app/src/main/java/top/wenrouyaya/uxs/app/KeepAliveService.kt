package top.wenrouyaya.uxs.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import top.wenrouyaya.uxs.R
import top.wenrouyaya.uxs.core.KeepAlivePolicy
import top.wenrouyaya.uxs.core.logInfo
import top.wenrouyaya.uxs.core.logWarn
import top.wenrouyaya.uxs.ui.MainActivity

/**
 * 「后台保活」 (Android 1.0 (2)): a foreground service of type mediaPlayback (the course pages play
 * video / audio; no time limit on Android 15+, unlike dataSync) with an ongoing low-importance
 * notification and a partial wake lock, so the process, its WebViews and their timers keep running
 * with the app in the background or the screen off. Started by [AppModel] when a run starts, stopped
 * when no account has run for [KeepAlivePolicy.GRACE_MS]. Every failure is caught: without the
 * service the app keeps working in the foreground as before.
 */
class KeepAliveService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: lastText
        lastText = text
        try {
            val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK else 0
            ServiceCompat.startForeground(this, NOTIFICATION_ID, build(this, text), type)
            running = true
        } catch (e: Exception) {
            logWarn("[keepalive] 前台服务启动失败（${e.javaClass.simpleName}），仅在前台运行")
            running = false
            stopSelf()
            return START_NOT_STICKY
        }
        acquireWakeLock()
        return START_NOT_STICKY
    }

    private fun acquireWakeLock() {
        try {
            val lock = wakeLock ?: (getSystemService(Context.POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "uXueScript:run").also {
                    it.setReferenceCounted(false)
                    wakeLock = it
                }
            // Re-armed on every start command; bounded so a lost stop can never hold the CPU forever.
            lock.acquire(WAKE_LOCK_MS)
        } catch (e: Exception) {
            logWarn("[keepalive] 无法保持 CPU 唤醒：${e.javaClass.simpleName}")
        }
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        // Only time-limited service types get this (not mediaPlayback); stop cleanly if it ever comes.
        logWarn("[keepalive] 系统要求结束前台服务")
        stopSelf()
    }

    override fun onDestroy() {
        running = false
        try {
            wakeLock?.takeIf { it.isHeld }?.release()
        } catch (_: Exception) {
        }
        wakeLock = null
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_ID = "uxs-run"
        private const val NOTIFICATION_ID = 1001
        private const val EXTRA_TEXT = "text"
        private const val WAKE_LOCK_MS = 10 * 60 * 60 * 1000L

        @Volatile var running = false; private set
        @Volatile private var lastText = KeepAlivePolicy.notificationText(emptyList())

        private fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            if (manager.getNotificationChannel(CHANNEL_ID) != null) return
            val channel = NotificationChannel(CHANNEL_ID, "后台运行", NotificationManager.IMPORTANCE_LOW).apply {
                description = "课程在后台或锁屏时继续运行的常驻通知"
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
            }
            manager.createNotificationChannel(channel)
        }

        private fun build(context: Context, text: String): Notification {
            ensureChannel(context)
            val open = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
            val pending = PendingIntent.getActivity(
                context, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            return NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_run)
                .setContentTitle(KeepAlivePolicy.TITLE)
                .setContentText(text)
                .setStyle(NotificationCompat.BigTextStyle().bigText(text))
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setShowWhen(false)
                .setCategory(NotificationCompat.CATEGORY_SERVICE)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
                .setContentIntent(pending)
                .build()
        }

        /** Starts the service; false when the system refuses (e.g. started from the background). */
        fun start(context: Context, text: String): Boolean {
            lastText = text
            return try {
                ContextCompat.startForegroundService(context, Intent(context, KeepAliveService::class.java).putExtra(EXTRA_TEXT, text))
                logInfo("[keepalive] 后台保活已开启（前台服务 + CPU 唤醒）")
                true
            } catch (e: Exception) {
                logWarn("[keepalive] 系统拒绝启动前台服务（${e.javaClass.simpleName}），本次仅在前台运行")
                false
            }
        }

        /** New notification text while the service runs. */
        fun update(context: Context, text: String) {
            if (text == lastText || !running) return
            lastText = text
            try {
                val manager = NotificationManagerCompat.from(context)
                if (manager.areNotificationsEnabled()) manager.notify(NOTIFICATION_ID, build(context, text))
            } catch (_: Exception) {
            }
        }

        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, KeepAliveService::class.java))
                logInfo("[keepalive] 后台保活已关闭")
            } catch (e: Exception) {
                logWarn("[keepalive] 关闭前台服务失败：${e.javaClass.simpleName}")
            }
        }
    }
}
