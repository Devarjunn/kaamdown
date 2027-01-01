package com.example.kaamdown

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.AtomicFile
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.util.Calendar
import java.util.concurrent.Executors

class ReminderReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_ALARM_WAKE = "com.example.kaamdown.ALARM_WAKE"
        const val ACTION_ALARM_SNOOZE = "com.example.kaamdown.ALARM_SNOOZE"
        const val ACTION_ALARM_DISMISS = "com.example.kaamdown.ALARM_DISMISS"
        var onClockChanged: (() -> Unit)? = null
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action == Intent.ACTION_TIME_CHANGED || action == Intent.ACTION_TIMEZONE_CHANGED) {
            onClockChanged?.invoke()
        }
        val appContext = context.applicationContext
        // FIX-03: Stop active alarm audio/vibration/notification IMMEDIATELY on receive,
        // never waiting behind queued ReminderStore.worker file or scheduling work.
        val entryId = intent.getStringExtra(AlarmService.EXTRA_ENTRY_ID)
        if (action == ACTION_ALARM_SNOOZE || action == ACTION_ALARM_DISMISS) {
            AlarmService.stopImmediate(appContext, expectedEntryId = entryId)
        }
        val pending = goAsync()
        ReminderStore.worker.execute {
            try {
                val store = ReminderStore(appContext)
                when (action) {
                    ACTION_ALARM_SNOOZE -> {
                        val mins = intent.getIntExtra(AlarmService.EXTRA_SNOOZE_MINUTES, 5)
                        if (!entryId.isNullOrBlank()) store.snoozeAlarm(entryId, mins)
                        else store.dispatch()
                    }
                    ACTION_ALARM_DISMISS -> {
                        if (!entryId.isNullOrBlank()) store.dismissAlarm(entryId)
                        else store.dispatch()
                    }
                    else -> store.dispatch()
                }
            } finally {
                pending.finish()
            }
        }
    }
}

/** Serialize Flutter changes, exact alarms, snoozes, and notifications cleanly across restarts. */
class ReminderStore(private val context: Context) {
    companion object {
        val worker = Executors.newSingleThreadExecutor()
        const val CHANNEL = "personal_reminders"
    }

    private val file = AtomicFile(File(context.noBackupFilesDir, "reminders.json"))
    private val alarms = requireNotNull(context.getSystemService(AlarmManager::class.java))
    private val notices = requireNotNull(context.getSystemService(NotificationManager::class.java))
    private val wake = PendingIntent.getBroadcast(
        context,
        0,
        Intent(context, ReminderReceiver::class.java),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
    private val alarmWake = PendingIntent.getBroadcast(
        context,
        1,
        Intent(context, ReminderReceiver::class.java).setAction(ReminderReceiver.ACTION_ALARM_WAKE),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun read(): JSONObject = try {
        JSONObject(String(file.readFully(), Charsets.UTF_8))
    } catch (_: FileNotFoundException) {
        JSONObject()
    }

    private fun persist(data: JSONObject) {
        val out = file.startWrite()
        try {
            out.write(data.toString().toByteArray(Charsets.UTF_8))
            file.finishWrite(out)
        } catch (error: Exception) {
            file.failWrite(out)
            throw error
        }
    }

    fun exactAllowed(): Boolean =
        Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()

    fun fullScreenAllowed(): Boolean =
        Build.VERSION.SDK_INT < 34 || notices.canUseFullScreenIntent()

    fun alarmChannelAllowed(): Boolean {
        if (Build.VERSION.SDK_INT < 26) return allowed()
        val ch = notices.getNotificationChannel(AlarmService.CHANNEL_ALARM) ?: return allowed()
        return ch.importance != NotificationManager.IMPORTANCE_NONE && allowed()
    }

    fun allowed(): Boolean {
        if (Build.VERSION.SDK_INT >= 26) {
            notices.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    "Personal reminders",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
            if (notices.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) {
                return false
            }
        }
        return Build.VERSION.SDK_INT < 24 || notices.areNotificationsEnabled()
    }

    // Also works when a cold-start refresh fails before Flutter knows the user.
    fun pauseHosted() {
        val active = read().optString("active")
        if (active.startsWith("hosted:")) update("close", active, null)
    }

    fun update(method: String, owner: String, payload: String?): String {
        val root = read()
        val previous = root.optString("active")
        if (method == "open" || method == "close") {
            if (method == "close" && previous != owner) return "{}"
            if (previous != owner || method == "close") {
                alarms.cancel(wake)
                alarms.cancel(alarmWake)
                AlarmService.stop(context)
                notices.cancelAll()
                val prior = root.optJSONObject(previous)
                prior?.put("paused", true)
                val old = prior?.optJSONObject("entries")
                if (old != null) for (id in old.keys()) old.getJSONObject(id).remove("title")
                root.remove("active")
            }
            if (method == "close") {
                persist(root)
                return "{}"
            }
            root.put("active", owner)
            if (!root.has(owner)) root.put(owner, JSONObject())
            persist(root)
        }
        check(root.optString("active") == owner)
        val state = root.getJSONObject(owner)
        if (method == "sync") {
            val next = JSONObject(requireNotNull(payload))
            val entries = next.getJSONObject("entries")
            val old = state.optJSONObject("entries") ?: JSONObject()
            val now = System.currentTimeMillis()
            val ringingId = AlarmService.activeEntryId

            for (id in old.keys()) {
                val before = old.getJSONObject(id)
                val after = entries.optJSONObject(id)
                if (after == null || after.optBoolean("done") ||
                    before.optLong("at") != after.optLong("at") ||
                    before.optString("title") != after.optString("title") ||
                    before.optString("mode", "notification") != after.optString("mode", "notification")
                ) {
                    notices.cancel(id, 1)
                    if (ringingId == id) AlarmService.stopImmediate(context, expectedEntryId = id)
                }
            }
            for (id in entries.keys()) {
                val row = entries.getJSONObject(id)
                val prior = old.optJSONObject(id)
                val at = row.getLong("at")
                val sameMoment = prior != null && prior.optLong("at") == at
                val snoozeUntil = if (sameMoment) prior.optLong("snoozeUntil", 0L) else 0L
                val sameKind = prior != null &&
                    prior.optString("mode", "notification") == row.optString("mode", "notification")

                if (snoozeUntil > now && !row.optBoolean("done") && sameKind) {
                    row.put("snoozeUntil", snoozeUntil)
                    row.put("fired", false)
                } else {
                    // Refresh neither replays delivered alerts nor drops future delayed alerts.
                    val fired = if (sameMoment) {
                        prior.optBoolean("fired") || (at <= now && (prior.optBoolean("done") ||
                            state.optBoolean("paused") || !state.optBoolean("enabled", true)))
                    } else {
                        at <= now
                    }
                    row.put("fired", fired)
                }
            }
            if (!next.optBoolean("enabled", true)) {
                AlarmService.stop(context)
                notices.cancelAll()
            }
            root.put(owner, next)
            persist(root)
            schedule(root)
        }
        return root.getJSONObject(owner)
            .put("allowed", allowed())
            .put("exactAllowed", exactAllowed())
            .put("fullScreenAllowed", fullScreenAllowed())
            .put("alarmChannelAllowed", alarmChannelAllowed())
            .toString()
    }

    fun snoozeAlarm(entryId: String, minutes: Int) {
        try {
            val root = read()
            val owner = root.optString("active")
            val state = root.optJSONObject(owner) ?: return
            val row = state.optJSONObject("entries")?.optJSONObject(entryId) ?: return
            if (row.optBoolean("done")) return
            val safeMin = minutes.coerceIn(5, 15)
            val target = System.currentTimeMillis() + safeMin * 60_000L
            row.put("snoozeUntil", target)
            row.put("fired", false)
            notices.cancel(entryId, 1)
            persist(root)
            schedule(root)
        } catch (_: Exception) {
        }
    }

    fun dismissAlarm(entryId: String) {
        try {
            val root = read()
            val owner = root.optString("active")
            val state = root.optJSONObject(owner) ?: return
            val row = state.optJSONObject("entries")?.optJSONObject(entryId)
            if (row != null) {
                row.put("fired", true)
                row.remove("snoozeUntil")
                persist(root)
            }
            notices.cancel(entryId, 1)
            schedule(root)
        } catch (_: Exception) {
        }
    }

    fun markAlarmTimedOut(entryId: String) {
        try {
            val root = read()
            val owner = root.optString("active")
            val state = root.optJSONObject(owner)
            val row = state?.optJSONObject("entries")?.optJSONObject(entryId)
            if (row != null) {
                row.put("fired", true)
                row.remove("snoozeUntil")
                persist(root)
            }
            show(
                id = "${entryId}_missed",
                missed = true,
                isAlarmFallback = false,
            )
            schedule(read())
        } catch (_: Exception) {
        }
    }

    fun dispatch() {
        try {
            schedule(read())
        } catch (_: Exception) {
            alarms.cancel(wake)
            alarms.cancel(alarmWake)
        }
    }

    private fun schedule(root: JSONObject) {
        val state = root.optJSONObject(root.optString("active")) ?: return
        val entries = state.optJSONObject("entries") ?: return
        if (state.optBoolean("paused") || !state.optBoolean("enabled", true) || !allowed()) {
            alarms.cancel(wake)
            alarms.cancel(alarmWake)
            return
        }
        val now = System.currentTimeMillis()
        val start = state.optInt("start", 22 * 60)
        val end = state.optInt("end", 22 * 60)
        val discreet = state.optBoolean("discreet", false)
        val sharedEnabled = state.optBoolean("sharedEnabled", true)
        val canExact = exactAllowed()

        var nextNotification = Long.MAX_VALUE
        var nextAlarm = Long.MAX_VALUE
        var changed = false

        // V3 personal migration: purge & cancel obsolete Shared (ws:) alerts when disabled.
        if (!sharedEnabled) {
            val sharedIds = mutableListOf<String>()
            for (id in entries.keys()) {
                if (id.startsWith("ws:")) sharedIds.add(id)
            }
            for (id in sharedIds) {
                entries.remove(id)
                notices.cancel(id, 1)
                if (AlarmService.activeEntryId == id) {
                    AlarmService.stopImmediate(context, expectedEntryId = id)
                }
                changed = true
            }
        }

        for (id in entries.keys()) {
            val row = entries.getJSONObject(id)
            if (row.optBoolean("done") || row.optBoolean("fired")) continue

            val at = row.getLong("at")
            val snoozeUntil = row.optLong("snoozeUntil", 0L)
            val targetAt = if (snoozeUntil > at) snoozeUntil else at
            val planned = afterQuiet(targetAt, start, end)
            val delivery = if (planned <= now) afterQuiet(now, start, end) else planned
            val isAlarm = row.optString("mode", "notification") == "alarm"

            if (delivery > now) {
                if (isAlarm && canExact) {
                    nextAlarm = minOf(nextAlarm, delivery)
                } else {
                    nextNotification = minOf(nextNotification, delivery)
                }
            } else {
                val title = row.optString("title")
                if (isAlarm && canExact) {
                    if (AlarmService.activeEntryId == null) {
                        AlarmService.start(
                            context = context,
                            entryId = id,
                            title = title,
                            discreet = discreet,
                            soundUri = row.optString("soundUri"),
                            vibrate = row.optBoolean("vibrate", true),
                            snoozeMinutes = row.optInt("snoozeMinutes", 5),
                            dueEpoch = at,
                        )
                    } else {
                        // Simultaneous alarm already ringing: surface second alarm clearly as notification.
                        show(id, isAlarmFallback = true)
                    }
                } else {
                    show(id, isAlarmFallback = isAlarm)
                }
                row.put("fired", true)
                row.remove("snoozeUntil")
                changed = true
            }
        }
        if (changed) persist(root)

        if (nextNotification == Long.MAX_VALUE) {
            alarms.cancel(wake)
        } else {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, nextNotification, wake)
        }

        if (nextAlarm == Long.MAX_VALUE || !canExact) {
            alarms.cancel(alarmWake)
        } else {
            try {
                val openPi = PendingIntent.getActivity(
                    context,
                    2,
                    Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
                alarms.setAlarmClock(AlarmManager.AlarmClockInfo(nextAlarm, openPi), alarmWake)
            } catch (_: SecurityException) {
                // Exact permission revoked concurrently: degrade cleanly without crashing.
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, nextAlarm, wake)
            }
        }
    }

    private fun afterQuiet(epoch: Long, start: Int, end: Int): Long {
        if (start == end) return epoch
        val local = Calendar.getInstance().apply { timeInMillis = epoch }
        val minute = local.get(Calendar.HOUR_OF_DAY) * 60 + local.get(Calendar.MINUTE)
        val quiet = if (start <= end) minute in start until end else minute >= start || minute < end
        if (!quiet) return epoch
        if (minute >= end) local.add(Calendar.DAY_OF_MONTH, 1)
        local.set(Calendar.HOUR_OF_DAY, end / 60)
        local.set(Calendar.MINUTE, end % 60)
        local.set(Calendar.SECOND, 0)
        local.set(Calendar.MILLISECOND, 0)
        return local.timeInMillis
    }

    @Suppress("DEPRECATION")
    private fun show(id: String, isAlarmFallback: Boolean, missed: Boolean = false) {
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL)
        else Notification.Builder(context)
        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val fallbackLabel = if (isAlarmFallback) "Alarm reminder from Kaamdown" else "1 reminder from Kaamdown"
        val notification = builder.setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(if (isAlarmFallback) "Kaamdown Alarm" else "Kaamdown")
            .setContentText(if (missed) "Missed alarm from Kaamdown" else fallbackLabel)
            .setContentIntent(open)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setCategory(if (isAlarmFallback) Notification.CATEGORY_ALARM else Notification.CATEGORY_REMINDER)
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .build()
        notices.notify(id, 1, notification)
    }
}
