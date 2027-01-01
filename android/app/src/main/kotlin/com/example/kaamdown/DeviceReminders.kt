package com.example.kaamdown

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class DeviceReminders(private val activity: Activity, messenger: BinaryMessenger) {
    companion object { const val REQUEST_NOTIFICATIONS = 7106 }

    private val channel = MethodChannel(messenger, "kaamdown/reminders")
    private val mainHandler = Handler(Looper.getMainLooper())
    private val store = ReminderStore(activity.applicationContext)
    private var pending: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "open", "sync", "close" -> {
                        val owner = requireNotNull(call.argument<String>("owner"))
                        val payload = call.argument<String>("data")
                        ReminderStore.worker.execute {
                            val response = try {
                                store.update(call.method, owner, payload)
                            } catch (_: Exception) {
                                null
                            }
                            mainHandler.post {
                                if (response == null) result.error("storage", null, null)
                                else result.success(response)
                            }
                        }
                    }
                    "permission" -> {
                        if (pending != null) result.error("busy", null, null)
                        else if (Build.VERSION.SDK_INT >= 33 &&
                            activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                            PackageManager.PERMISSION_GRANTED
                        ) {
                            pending = result
                            activity.requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                REQUEST_NOTIFICATIONS,
                            )
                        } else {
                            result.success(store.allowed())
                        }
                    }
                    "settings" -> {
                        val intent = if (Build.VERSION.SDK_INT >= 26) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                        } else {
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:" + activity.packageName),
                            )
                        }
                        activity.startActivity(intent)
                        result.success(null)
                    }
                    "exactSettings" -> {
                        val intent = if (Build.VERSION.SDK_INT >= 31) {
                            Intent(
                                Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                Uri.parse("package:" + activity.packageName),
                            )
                        } else if (Build.VERSION.SDK_INT >= 26) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                        } else {
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:" + activity.packageName),
                            )
                        }
                        activity.startActivity(intent)
                        result.success(null)
                    }
                    "fullScreenSettings" -> {
                        val intent = if (Build.VERSION.SDK_INT >= 34) {
                            Intent(
                                Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
                                Uri.parse("package:" + activity.packageName),
                            )
                        } else if (Build.VERSION.SDK_INT >= 26) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                        } else {
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.parse("package:" + activity.packageName),
                            )
                        }
                        activity.startActivity(intent)
                        result.success(null)
                    }
                    "alarmSounds" -> {
                        ReminderStore.worker.execute {
                            val list = readAlarmSounds()
                            mainHandler.post { result.success(list) }
                        }
                    }
                    "stopAlarm" -> {
                        AlarmService.stop(activity.applicationContext)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: RuntimeException) {
                if (pending === result) pending = null
                result.error("unavailable", null, null)
            }
        }
    }

    private fun readAlarmSounds(): List<Map<String, String>> {
        val items = mutableListOf(mapOf("uri" to "", "title" to "Device default"))
        try {
            val manager = RingtoneManager(activity).apply {
                setType(RingtoneManager.TYPE_ALARM)
            }
            val cursor = manager.cursor
            var count = 0
            while (cursor != null && cursor.moveToNext() && count < 20) {
                val title = cursor.getString(RingtoneManager.TITLE_COLUMN_INDEX) ?: continue
                val uri = manager.getRingtoneUri(cursor.position)?.toString() ?: continue
                if (items.none { it["uri"] == uri }) {
                    items.add(mapOf("uri" to uri, "title" to title))
                    count++
                }
            }
        } catch (_: Exception) {
            // Keep Device default option when ringtone enumeration is restricted.
        }
        return items
    }

    fun permissionResult() {
        pending?.success(store.allowed())
        pending = null
    }

    fun dispose() {
        pending?.success(false)
        pending = null
        channel.setMethodCallHandler(null)
    }
}
