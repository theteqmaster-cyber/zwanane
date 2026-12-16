package com.mpas.zwanane.zwanane

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import kotlin.system.exitProcess

class ZwananeBackgroundService : Service() {

    companion object {
        const val CHANNEL_ID = "zwanane_mesh_service_channel"
        const val NOTIFICATION_ID = 41820

        const val ACTION_START = "com.mpas.zwanane.ACTION_START"
        const val ACTION_STOP = "com.mpas.zwanane.ACTION_STOP"
        const val ACTION_UPDATE = "com.mpas.zwanane.ACTION_UPDATE"
        const val ACTION_EXIT = "com.mpas.zwanane.ACTION_EXIT"

        const val EXTRA_STATUS = "extra_status"
        const val EXTRA_PEER_COUNT = "extra_peer_count"

        var isRunning = false
            private set

        fun startService(context: Context, status: String = "Active • Mesh online", peerCount: Int = 0) {
            val intent = Intent(context, ZwananeBackgroundService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_STATUS, status)
                putExtra(EXTRA_PEER_COUNT, peerCount)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun updateNotification(context: Context, status: String, peerCount: Int) {
            if (!isRunning) return
            val intent = Intent(context, ZwananeBackgroundService::class.java).apply {
                action = ACTION_UPDATE
                putExtra(EXTRA_STATUS, status)
                putExtra(EXTRA_PEER_COUNT, peerCount)
            }
            context.startService(intent)
        }

        fun stopService(context: Context) {
            val intent = Intent(context, ZwananeBackgroundService::class.java).apply {
                action = ACTION_STOP
            }
            context.startService(intent)
        }
    }

    private var multicastLock: WifiManager.MulticastLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private val timioHandler = Handler(Looper.getMainLooper())
    private val timioTicker = object : Runnable {
        override fun run() {
            try {
                TimioNotificationHelper.evaluateStoredScheduleFromBackground(applicationContext)
            } catch (_: Exception) {}
            timioHandler.postDelayed(this, 60_000L)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        TimioNotificationHelper.ensureChannels(applicationContext)
        acquireLocks()
        isRunning = true
        timioHandler.postDelayed(timioTicker, 15_000L)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_START

        when (action) {
            ACTION_STOP -> {
                stopForeground(true)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_EXIT -> {
                stopForeground(true)
                stopSelf()
                exitProcess(0)
            }
            ACTION_UPDATE -> {
                val status = intent?.getStringExtra(EXTRA_STATUS) ?: "Mesh online"
                val peerCount = intent?.getIntExtra(EXTRA_PEER_COUNT, 0) ?: 0
                updateNotificationContent(status, peerCount)
            }
            else -> {
                val status = intent?.getStringExtra(EXTRA_STATUS) ?: "Mesh standby"
                val peerCount = intent?.getIntExtra(EXTRA_PEER_COUNT, 0) ?: 0
                val notification = buildNotification(status, peerCount)
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        startForeground(
                            NOTIFICATION_ID,
                            notification,
                            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                        )
                    } else {
                        startForeground(NOTIFICATION_ID, notification)
                    }
                } catch (_: Exception) {
                    try {
                        startForeground(NOTIFICATION_ID, notification)
                    } catch (_: Exception) {}
                }
            }
        }

        return START_STICKY
    }

    private fun acquireLocks() {
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            multicastLock = wifi?.createMulticastLock("Zwanane:MulticastLock")?.apply {
                setReferenceCounted(false)
                acquire()
            }

            val lockMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                @Suppress("DEPRECATION")
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wifi?.createWifiLock(lockMode, "Zwanane:WifiLock")?.apply {
                setReferenceCounted(false)
                acquire()
            }

            val power = applicationContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
            wakeLock = power?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Zwanane:WakeLock")?.apply {
                setReferenceCounted(false)
                acquire(24 * 60 * 60 * 1000L) // 24 hours max
            }
        } catch (_: Exception) {}
    }

    private fun releaseLocks() {
        try {
            multicastLock?.let { if (it.isHeld) it.release() }
            wifiLock?.let { if (it.isHeld) it.release() }
            wakeLock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {}
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Zwanane Mesh Service",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Keeps Zwanane peer discovery and synchronization active in background"
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(status: String, peerCount: Int): Notification {
        // Tap notification to open app
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        // Exit action button
        val exitIntent = Intent(this, ExitReceiver::class.java).apply {
            action = ACTION_EXIT
        }
        val exitPendingIntent = PendingIntent.getBroadcast(
            this,
            1,
            exitIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val peerText = if (peerCount > 0) "$peerCount peer${if (peerCount > 1) "s" else ""} connected" else "Listening for peers"
        val subtitle = "$status • $peerText"

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Zwanane Mesh Network")
            .setContentText(subtitle)
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setContentIntent(contentPendingIntent)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "EXIT", exitPendingIntent)
            .build()
    }

    private fun updateNotificationContent(status: String, peerCount: Int) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        manager?.notify(NOTIFICATION_ID, buildNotification(status, peerCount))
    }

    override fun onDestroy() {
        isRunning = false
        timioHandler.removeCallbacks(timioTicker)
        releaseLocks()
        super.onDestroy()
    }
}

class ExitReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null) return
        try {
            ZwananeBackgroundService.stopService(context)
            MainActivity.instance?.finishAffinity()
        } catch (_: Exception) {}
        exitProcess(0)
    }
}
