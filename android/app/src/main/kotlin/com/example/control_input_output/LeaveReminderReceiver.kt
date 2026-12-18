package com.example.control_input_output

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

class LeaveReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val reminders = LeaveReminders(context)
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED -> reminders.rescheduleFuture()
            LeaveReminders.ALARM_ACTION -> reminders.deliver()
        }
    }
}

internal class LeaveReminders(private val context: Context) {
    private val prefs = context.getSharedPreferences("leave_reminders", Context.MODE_PRIVATE)
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val notifications = context.getSystemService(NotificationManager::class.java)

    fun confirm() {
        clear()
        setSchedule(System.currentTimeMillis(), PROVISIONAL, 0)
    }

    fun sync(leftAt: Long, elapsedMs: Long) {
        val start = prefs.getLong("device_start", 0)
        val savedLeftAt = prefs.getLong("server_start", 0)
        if (start != 0L && savedLeftAt == leftAt) {
            scheduleNext()
            return
        }
        val correctedStart = System.currentTimeMillis() - elapsedMs.coerceAtLeast(0)
        // Al confirmar, la hora del servidor se conoce en la siguiente consulta.
        val next = if (savedLeftAt == PROVISIONAL) prefs.getInt("next", 0) else 0
        if (savedLeftAt != PROVISIONAL) clear()
        setSchedule(correctedStart, leftAt, next)
    }

    private fun setSchedule(start: Long, serverStart: Long, next: Int) {
        prefs.edit()
            .putLong("device_start", start)
            .putLong("server_start", serverStart)
            .putInt("next", next)
            .apply()
        rescheduleFuture()
    }

    // Al conocer una salida por primera vez o al reiniciar, se omiten avisos vencidos.
    fun rescheduleFuture() {
        val start = prefs.getLong("device_start", 0)
        if (start == 0L) return
        val now = System.currentTimeMillis()
        val firstFuture = minutes.indexOfFirst { start + it * MINUTE > now }
        val next = maxOf(prefs.getInt("next", 0), if (firstFuture == -1) minutes.size else firstFuture)
        prefs.edit().putInt("next", next).apply()
        scheduleNext()
    }

    private fun scheduleNext() {
        val start = prefs.getLong("device_start", 0)
        val next = minutes.getOrNull(prefs.getInt("next", 0))
        if (start == 0L || next == null || !notifications.areNotificationsEnabled()) {
            alarms.cancel(alarmIntent())
            return
        }
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, start + next * MINUTE, alarmIntent())
    }

    fun shouldRequestPermission(): Boolean {
        if (prefs.getLong("device_start", 0) == 0L || prefs.getInt("next", 0) >= minutes.size ||
            prefs.getBoolean("permission_requested", false)
        ) return false
        prefs.edit().putBoolean("permission_requested", true).apply()
        return true
    }

    fun clear() {
        prefs.edit().remove("device_start").remove("server_start").remove("next").apply()
        alarms.cancel(alarmIntent())
        notifications.cancel(NOTIFICATION_ID)
    }

    fun deliver() {
        val start = prefs.getLong("device_start", 0)
        if (start == 0L) return
        val next = prefs.getInt("next", 0)
        val elapsed = System.currentTimeMillis() - start
        val lastDue = minutes.indexOfLast { it * MINUTE <= elapsed }
        if (lastDue >= next) {
            // Si Android agrupó avisos, solo se muestra el más reciente.
            prefs.edit().putInt("next", lastDue + 1).apply()
            showNotification(minutes[lastDue])
        }
        scheduleNext()
    }

    private fun showNotification(minutesOutside: Int) {
        if (!notifications.areNotificationsEnabled()) return
        val openApp = PendingIntent.getActivity(
            context, NOTIFICATION_ID,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Recordatorios de salida", NotificationManager.IMPORTANCE_DEFAULT),
            )
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setDefaults(Notification.DEFAULT_SOUND)
        }
        val duration = if (minutesOutside == 60) "1 hora" else "$minutesOutside minutos"
        notifications.notify(
            NOTIFICATION_ID,
            builder.setSmallIcon(android.R.drawable.ic_dialog_info)
                .setContentTitle("Han pasado $duration desde tu salida")
                .setContentText("Si ya regresaste, recuerda registrar tu retorno.")
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setContentIntent(openApp)
                .setAutoCancel(true)
                .build(),
        )
    }

    private fun alarmIntent() = PendingIntent.getBroadcast(
        context, NOTIFICATION_ID,
        Intent(context, LeaveReminderReceiver::class.java).setAction(ALARM_ACTION),
        PendingIntent.FLAG_IMMUTABLE,
    )

    companion object {
        const val ALARM_ACTION = "com.example.control_input_output.LEAVE_REMINDER"
        private const val CHANNEL_ID = "leave_reminders"
        private const val NOTIFICATION_ID = 610
        private const val PROVISIONAL = -1L
        private const val MINUTE = 60_000L
        private val minutes = intArrayOf(10, 20, 30, 60)
    }
}
