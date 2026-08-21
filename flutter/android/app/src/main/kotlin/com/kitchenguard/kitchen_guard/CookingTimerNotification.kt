package com.kitchenguard.kitchen_guard

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

object CookingTimerNotification {
    private const val CHANNEL_ID = "kitchen_guard_timer_status_v3"
    private const val CHANNEL_NAME = "조리 및 타이머 상태"
    internal const val NOTIFICATION_ID = 2100
    private const val PREFERENCES_NAME = "kitchen_guard_timer_notification"
    private const val ENDS_AT_KEY = "ends_at"
    const val RESTORE_ACTION =
        "com.kitchenguard.kitchen_guard.RESTORE_COOKING_TIMER_NOTIFICATION"

    fun show(context: Context, endsAt: Long) {
        val applicationContext = context.applicationContext
        val remainingMilliseconds = endsAt - System.currentTimeMillis()
        if (remainingMilliseconds <= 0L) {
            cancel(applicationContext)
            return
        }

        applicationContext
            .getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)
            .edit()
            .putLong(ENDS_AT_KEY, endsAt)
            .apply()

        val serviceIntent = Intent(applicationContext, CookingTimerService::class.java).apply {
            putExtra(ENDS_AT_KEY, endsAt)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            applicationContext.startForegroundService(serviceIntent)
        } else {
            applicationContext.startService(serviceIntent)
        }
    }

    internal fun build(context: Context, endsAt: Long): Notification? {
        val remainingMilliseconds = endsAt - System.currentTimeMillis()
        if (remainingMilliseconds <= 0L) return null

        val notificationManager = context
            .getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        createChannel(notificationManager)

        val launchIntent = context.packageManager
            .getLaunchIntentForPackage(context.packageName)
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(
                context,
                NOTIFICATION_ID,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val restoreIntent = Intent(context, CookingTimerDismissedReceiver::class.java).apply {
            action = RESTORE_ACTION
        }
        val deleteIntent = PendingIntent.getBroadcast(
            context,
            NOTIFICATION_ID,
            restoreIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val notificationBuilder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        notificationBuilder
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("조리 타이머 진행 중")
            .setContentText("남은 시간이 끝나면 조리를 자동으로 종료합니다.")
            .setCategory(Notification.CATEGORY_STOPWATCH)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setOnlyAlertOnce(true)
            .setShowWhen(true)
            .setWhen(endsAt)
            .setUsesChronometer(true)
            .setDeleteIntent(deleteIntent)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            notificationBuilder.setChronometerCountDown(true)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notificationBuilder.setTimeoutAfter(remainingMilliseconds)
        }
        if (contentIntent != null) {
            notificationBuilder.setContentIntent(contentIntent)
        }

        return notificationBuilder.build()
    }

    fun restore(context: Context) {
        val endsAt = context.applicationContext
            .getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)
            .getLong(ENDS_AT_KEY, 0L)
        if (endsAt > System.currentTimeMillis()) {
            show(context, endsAt)
        } else {
            cancel(context)
        }
    }

    fun cancel(context: Context) {
        val applicationContext = context.applicationContext
        clearStoredEnd(applicationContext)
        applicationContext.stopService(
            Intent(applicationContext, CookingTimerService::class.java),
        )
        val notificationManager = applicationContext
            .getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        notificationManager.cancel(NOTIFICATION_ID)
    }

    internal fun storedEndsAt(context: Context): Long = context
        .getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)
        .getLong(ENDS_AT_KEY, 0L)

    internal fun clearStoredEnd(context: Context) {
        context.getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)
            .edit()
            .remove(ENDS_AT_KEY)
            .apply()
    }

    private fun createChannel(notificationManager: NotificationManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "진행 중인 조리와 조리 타이머 상태"
            setSound(null, null)
            enableVibration(false)
        }
        notificationManager.createNotificationChannel(channel)
    }
}

class CookingTimerService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var endsAt = 0L
    private val notificationWatchdog = object : Runnable {
        override fun run() {
            if (endsAt <= System.currentTimeMillis()) {
                stopTimerService()
                return
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val notificationManager = getSystemService(
                    Context.NOTIFICATION_SERVICE,
                ) as NotificationManager
                val isVisible = notificationManager.activeNotifications.any {
                    it.id == CookingTimerNotification.NOTIFICATION_ID
                }
                if (!isVisible) {
                    CookingTimerNotification.build(this@CookingTimerService, endsAt)
                        ?.let { notification ->
                            startForeground(
                                CookingTimerNotification.NOTIFICATION_ID,
                                notification,
                            )
                        }
                }
            }
            handler.postDelayed(this, 1000L)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        endsAt = intent?.getLongExtra("ends_at", 0L)
            ?.takeIf { it > 0L }
            ?: CookingTimerNotification.storedEndsAt(this)
        val notification = CookingTimerNotification.build(this, endsAt)
        if (notification == null) {
            stopTimerService()
            return START_NOT_STICKY
        }

        startForeground(CookingTimerNotification.NOTIFICATION_ID, notification)
        handler.removeCallbacks(notificationWatchdog)
        handler.postDelayed(notificationWatchdog, 1000L)
        return START_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(notificationWatchdog)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun stopTimerService() {
        handler.removeCallbacks(notificationWatchdog)
        CookingTimerNotification.clearStoredEnd(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }
}

class CookingTimerDismissedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == CookingTimerNotification.RESTORE_ACTION) {
            CookingTimerNotification.restore(context)
        }
    }
}
