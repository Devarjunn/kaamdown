package com.example.kaamdown

import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import java.util.concurrent.atomic.AtomicInteger

/**
 * Foreground service responsible for playing Kaamdown alarm sound/vibration,
 * displaying ongoing Snooze/Dismiss controls (and eligible full-screen UI when
 * locked/screen-off), and enforcing a strict two-minute automatic ringing timeout.
 *
 * FIX-03: Supports synchronous `stopImmediate(context, expectedEntryId)` so
 * Snooze/Dismiss silence audio, cancel vibration, and dismiss the notification
 * immediately without waiting for ReminderStore.worker or Service.onDestroy().
 * Uses prepareAsync() with generation guards so main thread is never blocked.
 */
class AlarmService : Service() {
    companion object {
        const val CHANNEL_ALARM = "alarm_reminders_v25_wake"
        const val EXTRA_ENTRY_ID = "entry_id"
        const val EXTRA_TITLE = "title"
        const val EXTRA_DISCREET = "discreet"
        const val EXTRA_SOUND_URI = "sound_uri"
        const val EXTRA_VIBRATE = "vibrate"
        const val EXTRA_SNOOZE_MINUTES = "snooze_minutes"
        const val EXTRA_DUE_EPOCH = "due_epoch"
        const val TIMEOUT_MS = 120_000L
        const val NOTIF_ID = 41090

        private val playbackLock = Any()
        private val playbackGen = AtomicInteger(0)

        @Volatile
        var activeEntryId: String? = null
            private set

        @Volatile
        private var activeInstance: AlarmService? = null

        fun start(
            context: Context,
            entryId: String,
            title: String,
            discreet: Boolean,
            soundUri: String,
            vibrate: Boolean,
            snoozeMinutes: Int,
            dueEpoch: Long,
        ) {
            val intent = Intent(context, AlarmService::class.java).apply {
                putExtra(EXTRA_ENTRY_ID, entryId)
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_DISCREET, discreet)
                putExtra(EXTRA_SOUND_URI, soundUri)
                putExtra(EXTRA_VIBRATE, vibrate)
                putExtra(EXTRA_SNOOZE_MINUTES, snoozeMinutes)
                putExtra(EXTRA_DUE_EPOCH, dueEpoch)
            }
            if (Build.VERSION.SDK_INT >= 26) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        /**
         * Immediately stops audio playback, cancels vibration, clears the ringing
         * notification, and stops the service. If [expectedEntryId] is provided and
         * a different alarm is currently active, returns false without stopping it.
         */
        fun stopImmediate(context: Context, expectedEntryId: String? = null): Boolean {
            val serviceToStop: AlarmService?
            synchronized(playbackLock) {
                val current = activeEntryId
                if (!expectedEntryId.isNullOrBlank() && current != null && current != expectedEntryId) {
                    return false
                }
                playbackGen.incrementAndGet()
                activeEntryId = null
                serviceToStop = activeInstance
                serviceToStop?.stopPlaybackLocked()
            }
            serviceToStop?.cancelTimeout()
            val nm = context.getSystemService(NotificationManager::class.java)
            nm?.cancel(NOTIF_ID)
            if (serviceToStop != null) {
                serviceToStop.stopForegroundCompat()
                serviceToStop.stopSelf()
            } else {
                context.stopService(Intent(context, AlarmService::class.java))
            }
            return true
        }

        fun stop(context: Context) {
            stopImmediate(context, expectedEntryId = null)
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var currentId: String? = null

    private val timeoutRunnable = Runnable {
        val id = currentId
        stopImmediate(applicationContext, expectedEntryId = id)
        if (id != null) {
            ReminderStore.worker.execute {
                ReminderStore(applicationContext).markAlarmTimedOut(id)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        synchronized(playbackLock) {
            activeInstance = this
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val entryId = intent?.getStringExtra(EXTRA_ENTRY_ID)
        if (entryId.isNullOrBlank()) {
            stopSelf()
            return START_NOT_STICKY
        }
        val title = intent.getStringExtra(EXTRA_TITLE) ?: ""
        val discreet = intent.getBooleanExtra(EXTRA_DISCREET, false)
        val soundUri = intent.getStringExtra(EXTRA_SOUND_URI) ?: ""
        val vibrate = intent.getBooleanExtra(EXTRA_VIBRATE, true)
        val snoozeMin = intent.getIntExtra(EXTRA_SNOOZE_MINUTES, 5).coerceIn(5, 15)
        val dueEpoch = intent.getLongExtra(EXTRA_DUE_EPOCH, System.currentTimeMillis())

        val gen: Int
        synchronized(playbackLock) {
            activeInstance = this
            currentId = entryId
            activeEntryId = entryId
            gen = playbackGen.incrementAndGet()
            stopPlaybackLocked()
        }

        ensureAlarmChannel()
        val deviceLockedOrDark = isLockedOrScreenOff()

        val notif = buildNotification(
            entryId = entryId,
            title = title,
            discreet = discreet,
            snoozeMin = snoozeMin,
            dueEpoch = dueEpoch,
            useFullScreen = deviceLockedOrDark,
        )
        // Post foreground notification + fullScreenIntent FIRST while screen is still off.
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(
                NOTIF_ID,
                notif,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(NOTIF_ID, notif)
        }

        // Reinforce lockscreen launch for OEM ROMs (MIUI/HyperOS) and wake display AFTER.
        if (deviceLockedOrDark) {
            val nm = getSystemService(NotificationManager::class.java)
            val canFullScreen = Build.VERSION.SDK_INT < 34 || (nm?.canUseFullScreenIntent() == true)
            if (canFullScreen) {
                try {
                    startActivity(buildActivityIntent(entryId, title, discreet, snoozeMin, dueEpoch))
                } catch (_: Exception) {
                    // Android 14+ relies on fullScreenIntent when direct background launch is restricted.
                }
            }
            acquireBriefWakeLock()
        }

        startPlaybackAsync(soundUri, gen)
        if (vibrate) startVibration(gen)

        handler.removeCallbacks(timeoutRunnable)
        handler.postDelayed(timeoutRunnable, TIMEOUT_MS)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        cancelTimeout()
        synchronized(playbackLock) {
            playbackGen.incrementAndGet()
            stopPlaybackLocked()
            if (activeInstance === this) activeInstance = null
            if (currentId != null && activeEntryId == currentId) {
                activeEntryId = null
            }
            currentId = null
        }
        releaseWakeLock()
        super.onDestroy()
    }

    private fun cancelTimeout() {
        handler.removeCallbacks(timeoutRunnable)
    }

    private fun stopForegroundCompat() {
        try {
            if (Build.VERSION.SDK_INT >= 24) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
    }

    private fun isLockedOrScreenOff(): Boolean {
        val pm = getSystemService(PowerManager::class.java)
        val km = getSystemService(KeyguardManager::class.java)
        val interactive = pm?.isInteractive ?: true
        val locked = km?.isKeyguardLocked ?: false
        return !interactive || locked
    }

    @Suppress("DEPRECATION")
    private fun acquireBriefWakeLock() {
        try {
            releaseWakeLock()
            val pm = getSystemService(PowerManager::class.java) ?: return
            wakeLock = pm.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                    PowerManager.ACQUIRE_CAUSES_WAKEUP or
                    PowerManager.ON_AFTER_RELEASE,
                "kaamdown:alarm_wake",
            ).apply {
                setReferenceCounted(false)
                acquire(10_000L)
            }
        } catch (_: Exception) {
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {
        }
        wakeLock = null
    }

    private fun ensureAlarmChannel() {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = requireNotNull(getSystemService(NotificationManager::class.java))
        val channel = NotificationChannel(
            CHANNEL_ALARM,
            "Task alarms",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Ringing task alarms from Kaamdown"
            setSound(null, null)
            enableVibration(false)
            lockscreenVisibility = Notification.VISIBILITY_PRIVATE
        }
        nm.createNotificationChannel(channel)
    }

    private fun buildActivityIntent(
        entryId: String,
        title: String,
        discreet: Boolean,
        snoozeMin: Int,
        dueEpoch: Long,
    ): Intent = Intent(this, AlarmActivity::class.java).apply {
        data = Uri.parse("kaamdown://alarm/$entryId/activity")
        addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_NO_USER_ACTION,
        )
        putExtra(EXTRA_ENTRY_ID, entryId)
        putExtra(EXTRA_TITLE, title)
        putExtra(EXTRA_DISCREET, discreet)
        putExtra(EXTRA_SNOOZE_MINUTES, snoozeMin)
        putExtra(EXTRA_DUE_EPOCH, dueEpoch)
    }

    @Suppress("DEPRECATION")
    private fun buildNotification(
        entryId: String,
        title: String,
        discreet: Boolean,
        snoozeMin: Int,
        dueEpoch: Long,
        useFullScreen: Boolean,
    ): Notification {
        val nm = requireNotNull(getSystemService(NotificationManager::class.java))
        val displayTitle = "Alarm reminder from Kaamdown"
        val activityIntent = buildActivityIntent(entryId, title, discreet, snoozeMin, dueEpoch)
        val activityPi = PendingIntent.getActivity(
            this,
            7001,
            activityIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val snoozeIntent = Intent(this, ReminderReceiver::class.java).apply {
            action = ReminderReceiver.ACTION_ALARM_SNOOZE
            data = Uri.parse("kaamdown://alarm/$entryId/snooze")
            putExtra(EXTRA_ENTRY_ID, entryId)
            putExtra(EXTRA_SNOOZE_MINUTES, snoozeMin)
        }
        val snoozePi = PendingIntent.getBroadcast(
            this,
            7002,
            snoozeIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val dismissIntent = Intent(this, ReminderReceiver::class.java).apply {
            action = ReminderReceiver.ACTION_ALARM_DISMISS
            data = Uri.parse("kaamdown://alarm/$entryId/dismiss")
            putExtra(EXTRA_ENTRY_ID, entryId)
        }
        val dismissPi = PendingIntent.getBroadcast(
            this,
            7003,
            dismissIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val publicVersion = (if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL_ALARM)
        } else {
            Notification.Builder(this)
        }).setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("Kaamdown Alarm")
            .setContentText("Alarm reminder from Kaamdown")
            .setCategory(Notification.CATEGORY_ALARM)
            .build()

        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL_ALARM)
        } else {
            Notification.Builder(this).setPriority(Notification.PRIORITY_MAX)
        }
        builder.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("Kaamdown Alarm")
            .setContentText(displayTitle)
            .setPublicVersion(publicVersion)
            .setContentIntent(activityPi)
            .setOngoing(true)
            .setAutoCancel(false)
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .addAction(
                Notification.Action.Builder(
                    null,
                    "Snooze $snoozeMin min",
                    snoozePi,
                ).build(),
            )
            .addAction(
                Notification.Action.Builder(
                    null,
                    "Dismiss",
                    dismissPi,
                ).build(),
            )

        val canFullScreen = Build.VERSION.SDK_INT < 34 || nm.canUseFullScreenIntent()
        if (useFullScreen && canFullScreen) {
            builder.setFullScreenIntent(activityPi, true)
        }
        return builder.build()
    }

    private fun startPlaybackAsync(soundUriRaw: String, gen: Int) {
        val candidates = listOfNotNull(
            soundUriRaw.takeIf { it.isNotBlank() }?.let { Uri.parse(it) },
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
        )
        tryNextCandidate(candidates, 0, gen)
    }

    private fun tryNextCandidate(candidates: List<Uri>, index: Int, gen: Int) {
        if (index >= candidates.size || gen != playbackGen.get()) return
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val uri = candidates[index]
        try {
            val mp = MediaPlayer().apply {
                setAudioAttributes(attrs)
                setDataSource(this@AlarmService, uri)
                isLooping = true
                setOnPreparedListener { readyPlayer ->
                    synchronized(playbackLock) {
                        if (gen != playbackGen.get() || activeEntryId == null) {
                            try {
                                readyPlayer.release()
                            } catch (_: Exception) {
                            }
                            return@setOnPreparedListener
                        }
                        try {
                            readyPlayer.start()
                        } catch (_: Exception) {
                        }
                    }
                }
                setOnErrorListener { failedPlayer, _, _ ->
                    synchronized(playbackLock) {
                        if (player === failedPlayer) player = null
                    }
                    try {
                        failedPlayer.release()
                    } catch (_: Exception) {
                    }
                    tryNextCandidate(candidates, index + 1, gen)
                    true
                }
            }
            synchronized(playbackLock) {
                if (gen != playbackGen.get()) {
                    try {
                        mp.release()
                    } catch (_: Exception) {
                    }
                    return
                }
                player = mp
            }
            mp.prepareAsync()
        } catch (_: Exception) {
            tryNextCandidate(candidates, index + 1, gen)
        }
    }

    @Suppress("DEPRECATION")
    private fun startVibration(gen: Int) {
        if (gen != playbackGen.get()) return
        val vib = if (Build.VERSION.SDK_INT >= 31) {
            getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            getSystemService(VIBRATOR_SERVICE) as? Vibrator
        } ?: return
        synchronized(playbackLock) {
            if (gen != playbackGen.get()) return
            vibrator = vib
        }
        val pattern = longArrayOf(0L, 450L, 600L)
        if (Build.VERSION.SDK_INT >= 33) {
            val attrs = VibrationAttributes.Builder()
                .setUsage(VibrationAttributes.USAGE_ALARM)
                .build()
            vib.vibrate(VibrationEffect.createWaveform(pattern, 0), attrs)
        } else if (Build.VERSION.SDK_INT >= 26) {
            vib.vibrate(VibrationEffect.createWaveform(pattern, 0))
        } else {
            vib.vibrate(pattern, 0)
        }
    }

    private fun stopPlaybackLocked() {
        val mp = player
        player = null
        if (mp != null) {
            try {
                if (mp.isPlaying) mp.stop()
            } catch (_: Exception) {
            }
            try {
                mp.reset()
            } catch (_: Exception) {
            }
            try {
                mp.release()
            } catch (_: Exception) {
            }
        }
        val vib = vibrator
        vibrator = null
        try {
            vib?.cancel()
        } catch (_: Exception) {
        }
    }
}
