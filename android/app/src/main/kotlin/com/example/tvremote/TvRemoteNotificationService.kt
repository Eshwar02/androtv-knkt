package com.example.tvremote

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import io.flutter.plugin.common.MethodChannel

internal object TvRemoteNotificationBridge {
    @Volatile
    var methodChannel: MethodChannel? = null
}

class TvRemoteNotificationService : Service() {
    companion object {
        const val ACTION_UPDATE = "com.example.tvremote.UPDATE_REMOTE"
        const val ACTION_STOP = "com.example.tvremote.STOP_REMOTE"
        const val ACTION_CONTROL = "com.example.tvremote.CONTROL_REMOTE"
        const val EXTRA_NAME = "tv_name"
        const val EXTRA_CONNECTED = "tv_connected"
        const val EXTRA_POWER = "tv_power"
        const val EXTRA_POWER_KNOWN = "tv_power_known"
        const val EXTRA_MUTED = "tv_muted"
        const val EXTRA_MUTED_KNOWN = "tv_muted_known"
        const val EXTRA_CONTROL = "control"
        private const val CHANNEL_ID = "tv_remote_controls"
        private const val NOTIFICATION_ID = 6466
    }

    private var tvName = "TV remote"
    private var connected = false
    private var powerOn: Boolean? = null
    private var muted: Boolean? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopForegroundCompat()
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopForegroundCompat()
                stopSelf(startId)
                return START_NOT_STICKY
            }
            ACTION_CONTROL -> {
                val control = intent.getStringExtra(EXTRA_CONTROL)
                if (control != null) {
                    TvRemoteNotificationBridge.methodChannel?.invokeMethod(
                        "remoteNotificationAction",
                        control,
                    )
                }
                refreshNotification()
            }
            ACTION_UPDATE, null -> {
                intent?.getStringExtra(EXTRA_NAME)?.let { tvName = it }
                if (intent?.hasExtra(EXTRA_CONNECTED) == true) {
                    connected = intent.getBooleanExtra(EXTRA_CONNECTED, false)
                }
                if (intent?.hasExtra(EXTRA_POWER_KNOWN) == true) {
                    powerOn = if (intent.getBooleanExtra(EXTRA_POWER_KNOWN, false)) {
                        intent.getBooleanExtra(EXTRA_POWER, false)
                    } else {
                        null
                    }
                }
                if (intent?.hasExtra(EXTRA_MUTED_KNOWN) == true) {
                    muted = if (intent.getBooleanExtra(EXTRA_MUTED_KNOWN, false)) {
                        intent.getBooleanExtra(EXTRA_MUTED, false)
                    } else {
                        null
                    }
                }
                refreshNotification()
            }
        }
        return START_NOT_STICKY
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    private fun refreshNotification() {
        createNotificationChannel()
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val status = if (connected) "Connected to your TV" else "Reconnecting to your TV"
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(tvName)
            .setContentText(status)
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(action(
                android.R.drawable.ic_lock_power_off,
                when (powerOn) {
                    true -> "Turn off"
                    false -> "Turn on"
                    null -> "Power"
                },
                "power",
            ))
            .addAction(action(
                if (muted == true) android.R.drawable.ic_lock_silent_mode
                else android.R.drawable.ic_lock_silent_mode_off,
                if (muted == true) "Unmute" else "Mute",
                "mute",
            ))
            .addAction(action(android.R.drawable.ic_media_play, "Play / pause", "playPause"))
            .build()
    }

    private fun action(icon: Int, title: String, control: String): Notification.Action {
        val intent = Intent(this, TvRemoteNotificationService::class.java).apply {
            action = ACTION_CONTROL
            putExtra(EXTRA_CONTROL, control)
        }
        val pending = PendingIntent.getService(
            this,
            control.hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Action.Builder(icon, title, pending).build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "TV remote controls",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Keep your TV connection available and show remote controls."
                setShowBadge(false)
            },
        )
    }
}
