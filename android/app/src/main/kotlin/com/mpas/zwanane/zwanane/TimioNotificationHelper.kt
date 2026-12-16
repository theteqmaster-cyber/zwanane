package com.mpas.zwanane.zwanane

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

object TimioNotificationHelper {
    const val CHANNEL_ANCHOR = "zwanane_timio_anchor_channel"
    const val CHANNEL_ALERTS = "zwanane_timio_alerts_channel"
    const val NOTIF_ID_ANCHOR = 41888
    const val NOTIF_ID_START_ALERT = 41891
    const val NOTIF_ID_NUDGE = 41892
    const val NOTIF_ID_LOW = 41894

    private const val PREFS_NAME = "zwanane_timio_prefs"
    private const val KEY_SCHEDULE_JSON = "timio_schedule_json"
    private const val KEY_LAST_NUDGE_MS = "timio_last_nudge_ms"
    private const val KEY_LAST_LOW_MS = "timio_last_low_ms"

    const val ACTION_BLOCK_START = "com.mpas.zwanane.TIMIO_BLOCK_START"
    const val ACTION_PERIODIC_TICK = "com.mpas.zwanane.TIMIO_PERIODIC_TICK"

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return

        val anchorChannel = NotificationChannel(
            CHANNEL_ANCHOR,
            "Timio Live Timeline",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Always-visible lockscreen & status bar block showing what you must do right now"
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }

        val alertsChannel = NotificationChannel(
            CHANNEL_ALERTS,
            "Timio Timeline Alerts & Nudges",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "High-priority alerts when a Timio block starts, nudges, or runs out of scheduled blocks"
            enableVibration(true)
            setShowBadge(true)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }

        manager.createNotificationChannel(anchorChannel)
        manager.createNotificationChannel(alertsChannel)
    }

    fun syncScheduleAndUpdate(
        context: Context,
        scheduleJson: String,
        anchorTitle: String,
        anchorBody: String,
        showAnchor: Boolean
    ) {
        ensureChannels(context)
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putString(KEY_SCHEDULE_JSON, scheduleJson).apply()

        if (showAnchor) {
            showAnchorNotification(context, anchorTitle, anchorBody)
        } else {
            cancelAnchorNotification(context)
        }

        scheduleNextAlarms(context, scheduleJson)
    }

    fun showAnchorNotification(context: Context, title: String, body: String) {
        ensureChannels(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val pendingOpen = buildOpenAppIntent(context, 41888)

        val notif = NotificationCompat.Builder(context, CHANNEL_ANCHOR)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentIntent(pendingOpen)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()

        manager.notify(NOTIF_ID_ANCHOR, notif)
    }

    fun cancelAnchorNotification(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        manager?.cancel(NOTIF_ID_ANCHOR)
    }

    fun showHeadsUpAlert(context: Context, title: String, body: String, notificationId: Int) {
        ensureChannels(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val pendingOpen = buildOpenAppIntent(context, notificationId)

        val notif = NotificationCompat.Builder(context, CHANNEL_ALERTS)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentIntent(pendingOpen)
            .setAutoCancel(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .build()

        manager.notify(notificationId, notif)
    }

    fun evaluateStoredScheduleFromBackground(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_SCHEDULE_JSON, null) ?: return
        try {
            val root = JSONObject(raw)
            val settings = root.optJSONObject("settings") ?: return
            val blocks = root.optJSONArray("blocks")
            val nowMs = System.currentTimeMillis()
            val showAnchor = settings.optBoolean("persistent_notification_enabled", true)

            var activeTitle: String? = null
            var activeStart = 0L
            var activeEnd = 0L
            var nextTitle: String? = null
            var nextStart = 0L
            var remainingCount = 0

            if (blocks != null) {
                for (i in 0 until blocks.length()) {
                    val b = blocks.getJSONObject(i)
                    val s = b.optLong("start_ms", 0L)
                    val e = b.optLong("end_ms", 0L)
                    val t = b.optString("title", "Focus Block")
                    if (e <= nowMs) continue
                    remainingCount++
                    if (s <= nowMs && nowMs < e && activeTitle == null) {
                        activeTitle = t
                        activeStart = s
                        activeEnd = e
                    } else if (s > nowMs && nextTitle == null) {
                        nextTitle = t
                        nextStart = s
                    }
                }
            }

            val fmt = SimpleDateFormat("HH:mm", Locale.getDefault())
            if (showAnchor) {
                val (aTitle, aBody) = when {
                    activeTitle != null -> {
                        val remMin = ((activeEnd - nowMs) / 60000L).coerceAtLeast(1L)
                        val remText = if (remMin >= 60) "${remMin / 60}h ${remMin % 60}m left" else "${remMin}m left"
                        val nextHint = if (nextTitle != null) " • Next ${fmt.format(Date(nextStart))}: $nextTitle" else " • Last block on timeline!"
                        "⏳ NOW (${fmt.format(Date(activeStart))}–${fmt.format(Date(activeEnd))}): $activeTitle" to "$remText$nextHint"
                    }
                    nextTitle != null -> {
                        val untilMin = ((nextStart - nowMs) / 60000L).coerceAtLeast(1L)
                        val untilText = if (untilMin >= 60) "in ${untilMin / 60}h ${untilMin % 60}m" else "in ${untilMin}m"
                        "⏳ NEXT at ${fmt.format(Date(nextStart))}: $nextTitle" to "Starts $untilText • $remainingCount block(s) lined up"
                    }
                    else -> {
                        "⏳ Timio: Nothing Scheduled!" to "Open Zwanane to claim your next 48h timeline."
                    }
                }
                showAnchorNotification(context, aTitle, aBody)
            }

            if (isQuietNow(settings)) return

            // Periodic Shein/Alibaba-style nudge check
            val nudgeMin = settings.optInt("nudge_interval_minutes", 30)
            if (nudgeMin > 0) {
                val lastNudge = prefs.getLong(KEY_LAST_NUDGE_MS, 0L)
                if (nowMs - lastNudge >= nudgeMin * 60_000L) {
                    prefs.edit().putLong(KEY_LAST_NUDGE_MS, nowMs).apply()
                    if (activeTitle != null) {
                        val remMin = ((activeEnd - nowMs) / 60000L).coerceAtLeast(1L)
                        showHeadsUpAlert(
                            context,
                            "⏳ Timio Check: $activeTitle",
                            "You should be doing this right now ($remMin min left).",
                            NOTIF_ID_NUDGE
                        )
                    } else if (remainingCount == 0) {
                        showHeadsUpAlert(
                            context,
                            "⏳ Your Timio Timeline is Empty!",
                            "Claim what you must be doing for the next 48 hours.",
                            NOTIF_ID_NUDGE
                        )
                    }
                }
            }

            // Running-out-of-blocks warning
            val lowThreshold = settings.optInt("low_timeline_threshold_blocks", 1)
            if (remainingCount in 1..lowThreshold) {
                val lastLow = prefs.getLong(KEY_LAST_LOW_MS, 0L)
                if (nowMs - lastLow >= 2 * 60 * 60_000L) {
                    prefs.edit().putLong(KEY_LAST_LOW_MS, nowMs).apply()
                    showHeadsUpAlert(
                        context,
                        "⏳ Running Out of Timio Blocks!",
                        "Only $remainingCount block left — open Zwanane to extend your 48h timeline.",
                        NOTIF_ID_LOW
                    )
                }
            }
        } catch (_: Exception) {}
    }

    private fun scheduleNextAlarms(context: Context, scheduleJson: String) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        try {
            val root = JSONObject(scheduleJson)
            val settings = root.optJSONObject("settings") ?: return
            if (!settings.optBoolean("start_alerts_enabled", true)) return
            val blocks = root.optJSONArray("blocks") ?: return
            val nowMs = System.currentTimeMillis()

            // Schedule up to next 6 upcoming block-start alarms reliably
            var scheduled = 0
            for (i in 0 until blocks.length()) {
                if (scheduled >= 6) break
                val b = blocks.getJSONObject(i)
                val startMs = b.optLong("start_ms", 0L)
                val endMs = b.optLong("end_ms", 0L)
                if (startMs <= nowMs + 2_000L) continue

                val intent = Intent(context, TimioAlarmReceiver::class.java).apply {
                    action = ACTION_BLOCK_START
                    putExtra("title", b.optString("title", "Focus Block"))
                    putExtra("start_ms", startMs)
                    putExtra("end_ms", endMs)
                }
                val reqCode = 42000 + scheduled
                val pi = PendingIntent.getBroadcast(
                    context,
                    reqCode,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, startMs, pi)
                    } else {
                        alarmManager.set(AlarmManager.RTC_WAKEUP, startMs, pi)
                    }
                } catch (_: Exception) {}
                scheduled++
            }
        } catch (_: Exception) {}
    }

    fun isQuietNowFromPrefs(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_SCHEDULE_JSON, null) ?: return false
        return try {
            val settings = JSONObject(raw).optJSONObject("settings") ?: return false
            isQuietNow(settings)
        } catch (_: Exception) {
            false
        }
    }

    private fun isQuietNow(settings: JSONObject): Boolean {
        if (!settings.optBoolean("quiet_hours_enabled", true)) return false
        val cal = Calendar.getInstance()
        val cur = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        val start = settings.optInt("quiet_start_hour", 22) * 60 + settings.optInt("quiet_start_minute", 30)
        val end = settings.optInt("quiet_end_hour", 6) * 60 + settings.optInt("quiet_end_minute", 0)
        if (start == end) return false
        return if (start < end) (cur in start until end) else (cur >= start || cur < end)
    }

    private fun buildOpenAppIntent(context: Context, requestCode: Int): PendingIntent {
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}

class TimioAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) return
        if (intent.action == TimioNotificationHelper.ACTION_BLOCK_START) {
            TimioNotificationHelper.evaluateStoredScheduleFromBackground(context)
            if (!TimioNotificationHelper.isQuietNowFromPrefs(context)) {
                val title = intent.getStringExtra("title") ?: "Scheduled Block"
                val startMs = intent.getLongExtra("start_ms", System.currentTimeMillis())
                val endMs = intent.getLongExtra("end_ms", startMs + 3600_000L)
                val fmt = SimpleDateFormat("HH:mm", Locale.getDefault())
                TimioNotificationHelper.showHeadsUpAlert(
                    context,
                    "⏰ Time Reached: $title",
                    "${fmt.format(Date(startMs))} – ${fmt.format(Date(endMs))} • Start now!",
                    TimioNotificationHelper.NOTIF_ID_START_ALERT
                )
            }
        }
    }
}

