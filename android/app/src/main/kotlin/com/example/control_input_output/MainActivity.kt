package com.example.control_input_output

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "control_input_output/leave_reminders",
        ).setMethodCallHandler { call, result ->
            val reminders = LeaveReminders(this)
            try {
                when (call.method) {
                    "confirmed" -> reminders.confirm()
                    "sync" -> {
                        val leftAt = call.argument<Number>("leftAt")?.toLong()
                        val elapsed = call.argument<Number>("elapsedMs")?.toLong()
                        if (leftAt == null || elapsed == null) {
                            result.error("invalid_leave_time", "Falta la hora de salida.", null)
                            return@setMethodCallHandler
                        }
                        reminders.sync(leftAt, elapsed)
                    }
                    "clear" -> reminders.clear()
                    else -> {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                }
                if (call.method != "clear" &&
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                    checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
                    reminders.shouldRequestPermission()
                ) {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REMINDER_PERMISSION)
                }
                result.success(null)
            } catch (error: RuntimeException) {
                result.error("leave_reminder_error", error.javaClass.simpleName, null)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REMINDER_PERMISSION && grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            LeaveReminders(this).rescheduleFuture()
        }
    }

    private companion object {
        const val REMINDER_PERMISSION = 610
    }
}
