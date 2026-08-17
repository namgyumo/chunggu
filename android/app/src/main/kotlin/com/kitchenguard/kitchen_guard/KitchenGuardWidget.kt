package com.kitchenguard.kitchen_guard

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.os.Build
import android.os.SystemClock
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews

class KitchenGuardWidget : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        appWidgetIds.forEach { appWidgetId ->
            updateWidget(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle,
    ) {
        updateWidget(context, appWidgetManager, appWidgetId)
    }

    companion object {
        private const val PREFERENCES_NAME = "kitchen_guard_home_widget"
        private const val NAME_KEY = "name"
        private const val CONNECTION_KEY = "connection"
        private const val POWER_KEY = "is_powered_on"
        private const val COOKING_KEY = "is_cooking"
        private const val TEMPERATURE_KEY = "temperature"
        private const val HEAT_LEVEL_KEY = "heat_level"
        private const val TIMER_ENDS_AT_KEY = "timer_ends_at"
        private const val ACTION_TOGGLE_POWER = "togglePower"
        private const val ACTION_TOGGLE_COOKING = "toggleCooking"
        private const val ACTION_EMERGENCY_STOP = "emergencyStop"
        private var cachedLogo: Bitmap? = null

        fun updateState(
            context: Context,
            name: String,
            connection: String,
            isPoweredOn: Boolean,
            isCooking: Boolean,
            temperature: Int,
            heatLevel: Int,
            timerEndsAt: Long?,
        ) {
            context.applicationContext
                .getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString(NAME_KEY, name)
                .putString(CONNECTION_KEY, connection)
                .putBoolean(POWER_KEY, isPoweredOn)
                .putBoolean(COOKING_KEY, isCooking)
                .putInt(TEMPERATURE_KEY, temperature)
                .putInt(HEAT_LEVEL_KEY, heatLevel)
                .putLong(TIMER_ENDS_AT_KEY, timerEndsAt ?: 0L)
                .apply()
            updateAll(context)
        }

        private fun updateAll(context: Context) {
            val appWidgetManager = AppWidgetManager.getInstance(context)
            val componentName = ComponentName(context, KitchenGuardWidget::class.java)
            appWidgetManager.getAppWidgetIds(componentName).forEach { appWidgetId ->
                updateWidget(context, appWidgetManager, appWidgetId)
            }
        }

        private fun updateWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val state = readState(context)
            val views = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                RemoteViews(
                    mapOf(
                        SizeF(110f, 56f) to buildCompactViews(context, state),
                        SizeF(180f, 110f) to buildDetailedViews(
                            context,
                            state,
                            R.layout.kitchen_guard_widget,
                        ),
                        SizeF(250f, 180f) to buildDetailedViews(
                            context,
                            state,
                            R.layout.kitchen_guard_widget_controls,
                        ),
                    ),
                )
            } else {
                val options = appWidgetManager.getAppWidgetOptions(appWidgetId)
                val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
                val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
                when {
                    width < 180 || height < 100 -> buildCompactViews(context, state)
                    height >= 180 -> buildDetailedViews(
                        context,
                        state,
                        R.layout.kitchen_guard_widget_controls,
                    )
                    else -> buildDetailedViews(
                        context,
                        state,
                        R.layout.kitchen_guard_widget,
                    )
                }
            }
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        private fun readState(context: Context): WidgetState {
            val preferences = context.getSharedPreferences(
                PREFERENCES_NAME,
                Context.MODE_PRIVATE,
            )
            return WidgetState(
                name = preferences.getString(NAME_KEY, "우리 집 인덕션")
                    ?: "우리 집 인덕션",
                online = preferences.getString(CONNECTION_KEY, "offline") == "online",
                isPoweredOn = preferences.getBoolean(POWER_KEY, false),
                isCooking = preferences.getBoolean(COOKING_KEY, false),
                temperature = preferences.getInt(TEMPERATURE_KEY, 0),
                heatLevel = preferences.getInt(HEAT_LEVEL_KEY, 0),
                timerEndsAt = preferences.getLong(TIMER_ENDS_AT_KEY, 0L),
            )
        }

        private fun buildCompactViews(
            context: Context,
            state: WidgetState,
        ): RemoteViews = RemoteViews(
            context.packageName,
            R.layout.kitchen_guard_widget_compact,
        ).apply {
            applyCommonState(context, state, compact = true)
        }

        private fun buildDetailedViews(
            context: Context,
            state: WidgetState,
            layoutId: Int,
        ): RemoteViews = RemoteViews(context.packageName, layoutId).apply {
            applyCommonState(context, state, compact = false)
            applyLogo(context)
            setTextViewText(R.id.widget_device_name, state.name)
            val timerActive = state.isCooking &&
                state.timerEndsAt > System.currentTimeMillis()
            setViewVisibility(
                R.id.widget_timer_group,
                if (timerActive) View.VISIBLE else View.GONE,
            )
            if (timerActive) {
                setChronometer(
                    R.id.widget_timer,
                    SystemClock.elapsedRealtime() +
                        (state.timerEndsAt - System.currentTimeMillis()),
                    "타이머 %s",
                    true,
                )
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    setChronometerCountDown(R.id.widget_timer, true)
                }
            }
            if (layoutId == R.layout.kitchen_guard_widget_controls) {
                applyControlState(context, state)
            }
        }

        private fun RemoteViews.applyControlState(
            context: Context,
            state: WidgetState,
        ) {
            val online = state.online
            val cookingAvailable = online && state.isPoweredOn
            val stopAvailable = online && state.isPoweredOn

            setTextViewText(
                R.id.widget_power_control,
                if (state.isPoweredOn) "전원 끄기" else "전원 켜기",
            )
            setTextViewText(
                R.id.widget_cooking_control,
                when {
                    state.isCooking -> "조리 종료"
                    state.isPoweredOn -> "조리 시작"
                    else -> "전원 필요"
                },
            )
            setBoolean(R.id.widget_power_control, "setEnabled", online)
            setBoolean(R.id.widget_cooking_control, "setEnabled", cookingAvailable)
            setBoolean(R.id.widget_emergency_stop, "setEnabled", stopAvailable)
            setTextColor(
                R.id.widget_power_control,
                Color.parseColor(if (online) "#FFFFFFFF" else "#66FFFFFF"),
            )
            setTextColor(
                R.id.widget_cooking_control,
                Color.parseColor(if (cookingAvailable) "#FFFFFFFF" else "#66FFFFFF"),
            )
            setTextColor(
                R.id.widget_emergency_stop,
                Color.parseColor(if (stopAvailable) "#FFFFD7D7" else "#66FFFFFF"),
            )

            if (online) {
                setOnClickPendingIntent(
                    R.id.widget_power_control,
                    actionPendingIntent(context, ACTION_TOGGLE_POWER, 4201),
                )
            }
            if (cookingAvailable) {
                setOnClickPendingIntent(
                    R.id.widget_cooking_control,
                    actionPendingIntent(context, ACTION_TOGGLE_COOKING, 4202),
                )
            }
            if (stopAvailable) {
                setOnClickPendingIntent(
                    R.id.widget_emergency_stop,
                    actionPendingIntent(context, ACTION_EMERGENCY_STOP, 4203),
                )
            }
        }

        private fun actionPendingIntent(
            context: Context,
            action: String,
            requestCode: Int,
        ): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra(MainActivity.HOME_WIDGET_ACTION_EXTRA, action)
            }
            return PendingIntent.getActivity(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun RemoteViews.applyCommonState(
            context: Context,
            state: WidgetState,
            compact: Boolean,
        ) {
            setTextViewText(
                R.id.widget_connection,
                if (compact) {
                    "●"
                } else if (state.online) {
                    "● 연결됨"
                } else {
                    "● 연결 끊김"
                },
            )
            setTextColor(
                R.id.widget_connection,
                Color.parseColor(if (state.online) "#2DBE7F" else "#E65A5A"),
            )
            setTextViewText(
                R.id.widget_temperature,
                if (state.online) "${state.temperature}°C" else "--°C",
            )
            val status = when {
                !state.online -> if (compact) "연결 확인" else "기기 연결을 확인해 주세요"
                state.isCooking -> if (compact) {
                    "조리 중 · ${state.heatLevel}단"
                } else {
                    "조리 중 · 화력 ${state.heatLevel}단"
                }
                state.isPoweredOn -> if (compact) "대기 중" else "전원 켜짐 · 대기 중"
                else -> "전원 꺼짐"
            }
            setTextViewText(R.id.widget_cooking_status, status)

            val launchIntent = context.packageManager
                .getLaunchIntentForPackage(context.packageName)
            if (launchIntent != null) {
                val pendingIntent = PendingIntent.getActivity(
                    context,
                    4100,
                    launchIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
                setOnClickPendingIntent(R.id.widget_root, pendingIntent)
            }
        }

        private fun RemoteViews.applyLogo(context: Context) {
            val logo = cachedLogo ?: runCatching {
                context.assets.open(
                    "flutter_assets/assets/branding/hestia_logo.png",
                ).use { stream ->
                    BitmapFactory.decodeStream(
                        stream,
                        null,
                        BitmapFactory.Options().apply { inSampleSize = 16 },
                    )
                }
            }.getOrNull()?.also { cachedLogo = it }
            if (logo != null) {
                setImageViewBitmap(R.id.widget_logo, logo)
            }
        }

        private data class WidgetState(
            val name: String,
            val online: Boolean,
            val isPoweredOn: Boolean,
            val isCooking: Boolean,
            val temperature: Int,
            val heatLevel: Int,
            val timerEndsAt: Long,
        )
    }
}
