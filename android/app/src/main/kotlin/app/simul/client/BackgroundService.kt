package app.simul.client

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.provider.Settings
import android.util.Log

/**
 * Hält Simul am Leben, wenn das Fenster zu ist, und in einem Anruf das Mikrofon offen. Android
 * verlangt dafür eine dauerhafte Meldung.
 */
class BackgroundService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        running = this
        if (!goForeground()) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!isEnabled(this) && !inCall) {
            stopSelf()
            return START_NOT_STICKY
        }
        // Nach einem Neustart des Geräts oder des Dienstes gibt es noch keine laufende App.
        SimulEngine.ensure(this)
        return START_STICKY
    }

    override fun onDestroy() {
        running = null
        SimulEngine.release()
        super.onDestroy()
    }

    private fun goForeground(): Boolean {
        val notification = notification()
        if (inCall && mayRecord() && show(notification, withMicrophone = true)) return true
        return show(notification, withMicrophone = false)
    }

    private fun mayRecord() =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED

    private fun show(notification: Notification, withMicrophone: Boolean): Boolean =
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                var type = ServiceInfo.FOREGROUND_SERVICE_TYPE_NONE
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                }
                if (withMicrophone) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                startForeground(NOTIFICATION, notification, type)
            } else {
                startForeground(NOTIFICATION, notification)
            }
            true
        } catch (e: RuntimeException) {
            // Aus dem Hintergrund heraus erlaubt Android manches nicht.
            Log.w(TAG, "Kein Dienst im Vordergrund", e)
            false
        }

    private fun notification(): Notification {
        val open =
            PendingIntent.getActivity(
                this,
                0,
                Intent(this, MainActivity::class.java).setAction(Intent.ACTION_MAIN),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        val builder =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                getSystemService(NotificationManager::class.java)
                    .createNotificationChannel(
                        NotificationChannel(
                                CHANNEL,
                                "Im Hintergrund verbunden",
                                NotificationManager.IMPORTANCE_MIN,
                            )
                            .apply { setShowBadge(false) }
                    )
                Notification.Builder(this, CHANNEL)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this).setPriority(Notification.PRIORITY_MIN)
            }
        return builder
            .setSmallIcon(R.drawable.ic_stat_simul)
            .setContentTitle("Simul")
            .setContentText(if (inCall) "Anruf läuft" else "Empfängt Nachrichten und Anrufe")
            .setContentIntent(open)
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val TAG = "Simul"
        private const val CHANNEL = "background"
        // Chats benutzen beliebige andere Nummern, diese hier liegt außerhalb.
        private const val NOTIFICATION = -1
        private const val PREFERENCES = "background"
        private const val ENABLED = "enabled"

        @SuppressLint("StaticFieldLeak") // Endet mit onDestroy.
        private var running: BackgroundService? = null

        val isRunning: Boolean
            get() = running != null

        private var inCall = false

        fun isEnabled(context: Context): Boolean =
            context
                .getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
                .getBoolean(ENABLED, false)

        /** Gilt auch nach einem Neustart des Geräts, solange Simul noch nicht offen war. */
        fun setEnabled(context: Context, enabled: Boolean) {
            context
                .getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(ENABLED, enabled)
                .apply()
            update(context)
        }

        fun setInCall(context: Context, value: Boolean) {
            if (inCall == value) return
            inCall = value
            update(context)
        }

        fun update(context: Context) {
            val service = Intent(context, BackgroundService::class.java)
            if (!isEnabled(context) && !inCall) {
                // Startet er gerade erst, sieht er selbst, dass ihn niemand braucht.
                if (isRunning) context.stopService(service)
                return
            }
            running?.let {
                it.goForeground()
                return
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(service)
                } else {
                    context.startService(service)
                }
            } catch (e: RuntimeException) {
                Log.w(TAG, "Dienst startet erst beim nächsten Öffnen", e)
            }
        }

        fun isBatteryLimited(context: Context): Boolean =
            !context
                .getSystemService(PowerManager::class.java)
                .isIgnoringBatteryOptimizations(context.packageName)

        /** Öffnet die Frage des Systems. Ein Messenger zählt zu den erlaubten Gründen. */
        @SuppressLint("BatteryLife")
        fun askForBattery(activity: Activity): Boolean =
            try {
                activity.startActivity(
                    Intent(
                        Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                        Uri.parse("package:${activity.packageName}"),
                    )
                )
                true
            } catch (e: ActivityNotFoundException) {
                false
            }
    }
}

/** Nach dem Einschalten des Geräts und nach einem Update geht es ohne Öffnen weiter. */
class StartReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (
            intent.action == Intent.ACTION_BOOT_COMPLETED ||
                intent.action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            if (BackgroundService.isEnabled(context)) BackgroundService.update(context)
        }
    }
}
