package com.example.kaamdown

import android.app.Activity
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.IntentFilter
import android.os.PowerManager
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.text.format.DateFormat
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.util.Date

/**
 * Calm high-contrast lockscreen/fullscreen alarm screen matching Stitch
 * Variant 1 ("Centered Night Sanctuary") and Kaamdown's Night & Honey-Pot
 * palette (V2.5-06 / FIX-03 / FIX-04 / FEATURE-01).
 *
 * Pressing Snooze or Dismiss stops audio/vibration/notification SYNCHRONOUSLY
 * before handing persistence & rescheduling to ReminderReceiver/ReminderStore.
 * Preserves device security lock — never dismisses the keyguard.
 */
class AlarmActivity : Activity() {
    private var entryId: String = ""
    private var snoozeMinutes: Int = 5
    private var actionHandled: Boolean = false
    private var mascotView: AlarmMascotView? = null
    private var snoozeBtn: Button? = null
    private var dismissBtn: Button? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private val genericTitle = "Alarm reminder from Kaamdown"
    private var subject: TextView? = null
    private var resumed = false
    private var checkUntil = 0L
    private val checkUnlock = Runnable { refreshSubject() }
    private val lockReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == Intent.ACTION_SCREEN_OFF) {
                mainHandler.removeCallbacks(checkUnlock)
                subject?.text = genericTitle
            } else {
                refreshSubject()
            }
        }
    }

    // Start hidden. Showing over the keyguard never grants access to the title.
    private fun refreshSubject() {
        mainHandler.removeCallbacks(checkUnlock)
        val active = resumed && hasWindowFocus() && !actionHandled &&
            !intent.getBooleanExtra(AlarmService.EXTRA_DISCREET, true) &&
            getSystemService(PowerManager::class.java)?.isInteractive == true
        val visible = active && getSystemService(KeyguardManager::class.java)?.isKeyguardLocked == false
        val label = if (visible) {
            intent.getStringExtra(AlarmService.EXTRA_TITLE)?.takeIf { it.isNotBlank() } ?: genericTitle
        } else genericTitle
        if (subject?.text != label) subject?.text = label
        // An occluded keyguard can finish unlocking without a focus change or
        // after USER_PRESENT. Recheck only during the two-minute ringing window.
        if (active && !visible && SystemClock.elapsedRealtime() < checkUntil) {
            mainHandler.postDelayed(checkUnlock, 500L)
        }
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        refreshSubject()
    }

    override fun onPause() {
        resumed = false
        mainHandler.removeCallbacks(checkUnlock)
        subject?.text = genericTitle
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        refreshSubject()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(lockReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(lockReceiver, filter)
        }
        configureLockscreenWindow()
        renderIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        actionHandled = false
        renderIntent(intent)
    }

    override fun onDestroy() {
        unregisterReceiver(lockReceiver)
        mainHandler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private fun configureLockscreenWindow() {
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
        @Suppress("DEPRECATION")
        window.addFlags(
            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON,
        )
    }

    private val reducedMotion: Boolean
        get() = try {
            Settings.Global.getFloat(
                contentResolver,
                Settings.Global.ANIMATOR_DURATION_SCALE,
                1f,
            ) == 0f
        } catch (_: Exception) {
            false
        }

    private fun handleAlarmAction(isSnooze: Boolean) {
        if (actionHandled) return
        actionHandled = true
        val startedAt = SystemClock.elapsedRealtime()

        // 1. Immediate visual lock so duplicate taps cannot fire.
        snoozeBtn?.isEnabled = false
        dismissBtn?.isEnabled = false

        // 2. Immediately stop audio, vibration, timeout & ringing notification.
        AlarmService.stopImmediate(applicationContext, expectedEntryId = entryId)
        val silenceElapsed = SystemClock.elapsedRealtime() - startedAt
        Log.d(
            "KaamdownAlarm",
            "${if (isSnooze) "Snooze" else "Dismiss"} silenced entry=$entryId in ${silenceElapsed}ms",
        )

        // 3. Hand off persistence/rescheduling to ReminderReceiver background worker.
        val actionName = if (isSnooze) {
            ReminderReceiver.ACTION_ALARM_SNOOZE
        } else {
            ReminderReceiver.ACTION_ALARM_DISMISS
        }
        sendBroadcast(Intent(this, ReminderReceiver::class.java).apply {
            action = actionName
            putExtra(AlarmService.EXTRA_ENTRY_ID, entryId)
            putExtra(AlarmService.EXTRA_SNOOZE_MINUTES, snoozeMinutes)
        })

        // 4. Show brief calm mascot reaction while audio is ALREADY silent, then close.
        mascotView?.setMode(
            if (isSnooze) AlarmMascotView.Mode.SNOOZING else AlarmMascotView.Mode.DISMISSED,
        )
        if (reducedMotion) {
            finish()
        } else {
            mainHandler.postDelayed({ if (!isFinishing) finish() }, 180L)
        }
    }

    private fun renderIntent(src: Intent) {
        entryId = src.getStringExtra(AlarmService.EXTRA_ENTRY_ID) ?: ""
        snoozeMinutes = src.getIntExtra(AlarmService.EXTRA_SNOOZE_MINUTES, 5).coerceIn(5, 15)
        val dueEpoch = src.getLongExtra(AlarmService.EXTRA_DUE_EPOCH, System.currentTimeMillis())

        val night = Color.parseColor("#092F34")
        val deepTeal = Color.parseColor("#105B63")
        val vanilla = Color.parseColor("#FFFAD5")
        val honey = Color.parseColor("#FFD34E")
        val ochre = Color.parseColor("#DB9E36")

        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()

        val scroll = ScrollView(this).apply {
            isFillViewport = true
            setBackgroundColor(night)
        }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setBackgroundColor(night)
            setPadding(px(24), px(48), px(24), px(36))
        }

        val brand = TextView(this).apply {
            text = "KAAMDOWN"
            textSize = 13f
            letterSpacing = 0.22f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(honey)
            gravity = Gravity.CENTER
        }
        root.addView(brand)

        val timeText = DateFormat.getTimeFormat(this).format(Date(dueEpoch))
        val clockView = TextView(this).apply {
            text = timeText
            textSize = 52f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(vanilla)
            gravity = Gravity.CENTER
            setPadding(0, px(8), 0, px(12))
        }
        root.addView(clockView)

        val mascot = AlarmMascotView(this).apply {
            contentDescription = "Kaamdown mascot holding a ringing alarm clock"
            val size = px(188)
            layoutParams = LinearLayout.LayoutParams(size, size).apply {
                gravity = Gravity.CENTER_HORIZONTAL
                topMargin = px(8)
                bottomMargin = px(16)
            }
        }
        mascotView = mascot
        root.addView(mascot)

        // Folded vanilla paper ticket matching Stitch Variant 1.
        val ticketHost = FrameLayout(this).apply {
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = px(28)
            }
            layoutParams = lp
        }
        val cardBg = GradientDrawable().apply {
            setColor(vanilla)
            cornerRadius = px(16).toFloat()
            setStroke(px(2), ochre)
        }
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = cardBg
            setPadding(px(20), px(18), px(30), px(18))
        }
        val label = TextView(this).apply {
            text = "TASK REMINDER"
            textSize = 12f
            letterSpacing = 0.08f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(ochre)
            setPadding(0, 0, 0, px(6))
        }
        val titleView = TextView(this).apply {
            text = genericTitle
            textSize = 22f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(deepTeal)
        }
        card.addView(label)
        subject = titleView
        checkUntil = SystemClock.elapsedRealtime() + 120_000L
        refreshSubject()
        card.addView(titleView)
        ticketHost.addView(card)

        // Corner fold triangle accent in Honey/Ochre.
        val foldCorner = object : View(this) {
            private val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                color = honey
                style = android.graphics.Paint.Style.FILL
            }
            private val shadow = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                color = ochre
                style = android.graphics.Paint.Style.FILL
            }
            private val tri = android.graphics.Path()
            override fun onDraw(c: android.graphics.Canvas) {
                val s = width.toFloat()
                tri.reset()
                tri.moveTo(0f, 0f)
                tri.lineTo(s, s)
                tri.lineTo(0f, s)
                tri.close()
                c.drawPath(tri, paint)
                tri.reset()
                tri.moveTo(0f, 0f)
                tri.lineTo(s, 0f)
                tri.lineTo(s, s)
                tri.close()
                c.drawPath(tri, shadow)
            }
        }
        val foldSize = px(22)
        ticketHost.addView(
            foldCorner,
            FrameLayout.LayoutParams(foldSize, foldSize, Gravity.TOP or Gravity.END).apply {
                topMargin = px(2)
                marginEnd = px(2)
            },
        )
        root.addView(ticketHost)

        // Spacer pushes action pills comfortably toward thumb zone.
        root.addView(
            View(this),
            LinearLayout.LayoutParams(0, 0, 1f),
        )

        val snoozeBg = GradientDrawable().apply {
            setColor(honey)
            cornerRadius = px(28).toFloat()
        }
        val sBtn = Button(this).apply {
            text = "Snooze $snoozeMinutes minutes"
            textSize = 17f
            typeface = Typeface.DEFAULT_BOLD
            isAllCaps = false
            setTextColor(deepTeal)
            background = snoozeBg
            minimumHeight = px(56)
            val lp = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = px(14)
            }
            layoutParams = lp
            setOnClickListener { handleAlarmAction(isSnooze = true) }
        }
        snoozeBtn = sBtn
        root.addView(sBtn)

        val dismissBg = GradientDrawable().apply {
            setColor(Color.TRANSPARENT)
            cornerRadius = px(28).toFloat()
            setStroke(px(2), vanilla)
        }
        val dBtn = Button(this).apply {
            text = "Dismiss"
            textSize = 16f
            typeface = Typeface.DEFAULT_BOLD
            isAllCaps = false
            setTextColor(vanilla)
            background = dismissBg
            minimumHeight = px(52)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
            setOnClickListener { handleAlarmAction(isSnooze = false) }
        }
        dismissBtn = dBtn
        root.addView(dBtn)

        scroll.addView(root)
        setContentView(scroll)
    }
}
