package com.kitchenguard.kitchen_guard

import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        const val HOME_WIDGET_ACTION_EXTRA = "home_widget_action"
        private const val NOTIFICATION_SETTINGS_METHOD_CHANNEL =
            "com.kitchenguard.kitchen_guard/notification_settings"
        private const val COOKING_TIMER_METHOD_CHANNEL =
            "com.kitchenguard.kitchen_guard/cooking_timer"
        private const val HOME_WIDGET_METHOD_CHANNEL =
            "com.kitchenguard.kitchen_guard/home_widget"

        private var activeHomeWidgetChannel: MethodChannel? = null

        fun dispatchHomeWidgetAction(action: String): Boolean {
            val channel = activeHomeWidgetChannel ?: return false
            channel.invokeMethod("action", action)
            return true
        }
    }

    private var homeWidgetChannel: MethodChannel? = null
    private var pendingHomeWidgetAction: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingHomeWidgetAction = intent?.getStringExtra(HOME_WIDGET_ACTION_EXTRA)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NOTIFICATION_SETTINGS_METHOD_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openNotificationSettings" -> result.success(openNotificationSettings())
                else -> result.notImplemented()
            }
        }
        homeWidgetChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            HOME_WIDGET_METHOD_CHANNEL,
        ).also { channel ->
            activeHomeWidgetChannel = channel
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        KitchenGuardWidget.updateState(
                            context = this,
                            name = call.argument<String>("name") ?: "우리 집 인덕션",
                            connection = call.argument<String>("connection") ?: "offline",
                            isPoweredOn = call.argument<Boolean>("isPoweredOn") ?: false,
                            isCooking = call.argument<Boolean>("isCooking") ?: false,
                            temperature = call.argument<Number>("temperature")?.toInt() ?: 0,
                            heatLevel = call.argument<Number>("heatLevel")?.toInt() ?: 0,
                            timerEndsAt = call.argument<Number>("timerEndsAt")?.toLong(),
                        )
                        result.success(null)
                    }
                    "takePendingAction" -> {
                        val action = pendingHomeWidgetAction
                            ?: KitchenGuardWidget.takePendingAction(this)
                        pendingHomeWidgetAction = null
                        intent?.removeExtra(HOME_WIDGET_ACTION_EXTRA)
                        result.success(action)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            COOKING_TIMER_METHOD_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> {
                    val endsAt = call.argument<Number>("endsAt")?.toLong()
                    if (endsAt == null) {
                        result.error("invalid_ends_at", "endsAt is required", null)
                    } else {
                        CookingTimerNotification.show(this, endsAt)
                        result.success(null)
                    }
                }
                "cancel" -> {
                    CookingTimerNotification.cancel(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        if (activeHomeWidgetChannel === homeWidgetChannel) {
            activeHomeWidgetChannel = null
        }
        homeWidgetChannel = null
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = intent.getStringExtra(HOME_WIDGET_ACTION_EXTRA) ?: return
        val channel = homeWidgetChannel
        if (channel == null) {
            pendingHomeWidgetAction = action
        } else {
            channel.invokeMethod("action", action)
        }
        intent.removeExtra(HOME_WIDGET_ACTION_EXTRA)
    }

    private fun openNotificationSettings(): Boolean {
        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
            putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        }

        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
