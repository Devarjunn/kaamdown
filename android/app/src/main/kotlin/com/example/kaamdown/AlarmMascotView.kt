package com.example.kaamdown

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.provider.Settings
import android.view.View
import android.view.animation.LinearInterpolator
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.sin

/**
 * Lightweight native Android Canvas vector view ported directly from
 * ../svg/mascot_alarm_ringing_sprites.svg (256x256 canonical rig coordinates).
 * Zero Flutter startup overhead, cached Paths/Paints, independent joint pivots
 * (tail, legs, arms, torso, head, antenna, collar, clock, clock bells, ring waves),
 * and automatic reduced-motion compliance.
 */
class AlarmMascotView(context: Context) : View(context) {
    enum class Mode { RINGING, SNOOZING, DISMISSED }

    private val ink = Color.parseColor("#15545B")
    private val gold = Color.parseColor("#F4B43A")
    private val shade = Color.parseColor("#C97D24")
    private val cream = Color.parseColor("#FFF7D6")
    private val coral = Color.parseColor("#DE6B4D")
    private val glow = Color.parseColor("#FBE29D")

    private var mode: Mode = Mode.RINGING
    private var phase: Float = 0f
    private var animator: ValueAnimator? = null
    private var glowShader: RadialGradient? = null

    private val reducedMotion: Boolean
        get() = try {
            Settings.Global.getFloat(
                context.contentResolver,
                Settings.Global.ANIMATOR_DURATION_SCALE,
                1f,
            ) == 0f
        } catch (_: Exception) {
            false
        }

    // Cached Paints
    private val fillGold = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = gold }
    private val fillShade = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = shade }
    private val fillCream = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = cream }
    private val fillCoral = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = coral }
    private val fillGlow = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = glow }
    private val fillInk = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = ink }
    private val glowPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val dynamicFill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val dynamicStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }

    private fun inkStroke(width: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = ink
        style = Paint.Style.STROKE
        strokeWidth = width
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }

    private val strokeInk65 = inkStroke(6.5f)
    private val strokeInk55 = inkStroke(5.5f)
    private val strokeInk50 = inkStroke(5.0f)
    private val strokeInk45 = inkStroke(4.5f)
    private val strokeInk40 = inkStroke(4.0f)
    private val strokeInk35 = inkStroke(3.5f)
    private val strokeInk32 = inkStroke(3.2f)
    private val strokeInk25 = inkStroke(2.5f)
    private val tailOuter = inkStroke(15.0f)
    private val tailInner = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = gold
        style = Paint.Style.STROKE
        strokeWidth = 5.5f
        strokeCap = Paint.Cap.ROUND
    }

    // Cached Paths from mascot_alarm_ringing_sprites.svg
    private val tailPath = Path().apply {
        moveTo(158f, 188f)
        cubicTo(192f, 192f, 206f, 178f, 212f, 162f)
        cubicTo(216f, 151f, 226f, 149f, 229f, 156f)
    }
    private val legRect = RectF(-11f, -8f, 11f, 34f)
    private val legTipPath = Path().apply {
        moveTo(-11f, 19f)
        lineTo(11f, 19f)
        lineTo(11f, 23f)
        arcTo(RectF(-11f, 12f, 11f, 34f), 0f, 180f, false)
        close()
    }
    private val armRect = RectF(-10f, -6f, 10f, 38f)
    private val armTipPath = Path().apply {
        moveTo(-10f, 22f)
        lineTo(10f, 22f)
        lineTo(10f, 28f)
        arcTo(RectF(-10f, 18f, 10f, 38f), 0f, 180f, false)
        close()
    }
    private val torsoPath = Path().apply {
        moveTo(128f, 130f)
        cubicTo(156f, 130f, 172f, 148f, 172f, 174f)
        cubicTo(172f, 196f, 154f, 206f, 128f, 206f)
        cubicTo(102f, 206f, 84f, 196f, 84f, 174f)
        cubicTo(84f, 148f, 100f, 130f, 128f, 130f)
        close()
    }
    private val hipLeftPath = Path().apply {
        moveTo(85.4f, 161.4f)
        cubicTo(99f, 170f, 107f, 185f, 107.6f, 202.2f)
        cubicTo(93f, 197f, 84f, 187f, 84f, 174f)
        cubicTo(84f, 169.5f, 84.5f, 165f, 85.4f, 161.4f)
        close()
    }
    private val hipRightPath = Path().apply {
        moveTo(170.6f, 161.4f)
        cubicTo(157f, 170f, 149f, 185f, 148.4f, 202.2f)
        cubicTo(163f, 197f, 172f, 187f, 172f, 174f)
        cubicTo(172f, 169.5f, 171.5f, 165f, 170.6f, 161.4f)
        close()
    }
    private val headPath = Path().apply {
        moveTo(128f, 56f)
        cubicTo(166f, 56f, 184f, 72f, 184f, 98f)
        cubicTo(184f, 124f, 168f, 136f, 128f, 136f)
        cubicTo(88f, 136f, 72f, 124f, 72f, 98f)
        cubicTo(72f, 72f, 90f, 56f, 128f, 56f)
        close()
    }
    private val faceMaskPath = Path().apply {
        moveTo(128f, 75f)
        cubicTo(140f, 63f, 165f, 66f, 168f, 88f)
        cubicTo(169f, 95f, 164f, 99f, 166f, 105f)
        cubicTo(170f, 118f, 156f, 128f, 128f, 128f)
        cubicTo(100f, 128f, 86f, 118f, 90f, 105f)
        cubicTo(92f, 99f, 87f, 95f, 88f, 88f)
        cubicTo(91f, 66f, 116f, 63f, 128f, 75f)
        close()
    }
    private val antennaStemPath = Path().apply {
        moveTo(119f, 58f)
        quadTo(124f, 46f, 125f, 38f)
        lineTo(131f, 38f)
        quadTo(132f, 46f, 137f, 58f)
        close()
    }
    private val collarPath = Path().apply {
        moveTo(96f, 135f)
        quadTo(128f, 143f, 160f, 135f)
        lineTo(157f, 151f)
        quadTo(128f, 158f, 99f, 151f)
        close()
    }
    private val starGlowPath = Path().apply {
        moveTo(128f, 139f)
        lineTo(131.8f, 147.2f)
        lineTo(140.8f, 148.2f)
        lineTo(134.1f, 154.3f)
        lineTo(135.9f, 163.1f)
        lineTo(128f, 158.6f)
        lineTo(120.1f, 163.1f)
        lineTo(121.9f, 154.3f)
        lineTo(115.2f, 148.2f)
        lineTo(124.2f, 147.2f)
        close()
    }
    private val browAlertPath = Path().apply {
        moveTo(102f, 76f)
        quadTo(109f, 70f, 116f, 74f)
        moveTo(154f, 76f)
        quadTo(147f, 70f, 140f, 74f)
    }
    private val eyesHappyPath = Path().apply {
        moveTo(101f, 97f)
        quadTo(110f, 85f, 119f, 97f)
        moveTo(137f, 97f)
        quadTo(146f, 85f, 155f, 97f)
    }
    private val eyesSleepPath = Path().apply {
        moveTo(101f, 97f)
        quadTo(110f, 105f, 119f, 97f)
        moveTo(137f, 97f)
        quadTo(146f, 105f, 155f, 97f)
    }
    private val mouthHappyOpenPath = Path().apply {
        moveTo(115f, 110f)
        quadTo(128f, 125f, 141f, 110f)
        close()
    }
    private val mouthSoftSmilePath = Path().apply {
        moveTo(120f, 112f)
        quadTo(128f, 119f, 136f, 112f)
    }
    private val mouthShoutSmileLine = Path().apply {
        moveTo(122f, 118f)
        quadTo(128f, 114f, 134f, 118f)
    }
    private val clockHandsPath = Path().apply {
        moveTo(212f, 115f)
        lineTo(212f, 106f)
        moveTo(212f, 115f)
        lineTo(219f, 117f)
    }
    private val bellLeftPath = Path().apply {
        moveTo(191f, 101f)
        arcTo(RectF(189f, 88f, 209f, 108f), 160f, 105f, false)
        close()
    }
    private val bellRightPath = Path().apply {
        moveTo(218f, 90f)
        arcTo(RectF(215f, 88f, 235f, 108f), -75f, 105f, false)
        close()
    }
    private val waveL1 = Path().apply { moveTo(32f, 76f); quadTo(22f, 94f, 32f, 112f) }
    private val waveL2 = Path().apply { moveTo(22f, 68f); quadTo(10f, 94f, 22f, 120f) }
    private val waveR1 = Path().apply { moveTo(235f, 76f); quadTo(245f, 94f, 235f, 112f) }
    private val waveR2 = Path().apply { moveTo(244f, 68f); quadTo(254f, 94f, 244f, 120f) }
    private val shoutOval = RectF(119.5f, 107.5f, 136.5f, 122.5f)
    private val antennaRaysPath = Path().apply {
        moveTo(108f, 11f); lineTo(113f, 16f)
        moveTo(148f, 11f); lineTo(143f, 16f)
        moveTo(106f, 39f); lineTo(112f, 35f)
        moveTo(150f, 39f); lineTo(144f, 35f)
    }

    fun setMode(next: Mode) {
        if (mode == next) return
        mode = next
        if (next != Mode.RINGING) {
            stopAnimating()
            phase = 0f
        } else {
            startAnimating()
        }
        invalidate()
    }

    private fun startAnimating() {
        if (reducedMotion || mode != Mode.RINGING) return
        if (animator?.isRunning == true) return
        animator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 1400L // Brief ringing burst + calm coil beat to save battery.
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            addUpdateListener {
                phase = it.animatedValue as Float
                invalidate()
            }
            start()
        }
    }

    private fun stopAnimating() {
        animator?.cancel()
        animator = null
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        startAnimating()
    }

    override fun onDetachedFromWindow() {
        stopAnimating()
        super.onDetachedFromWindow()
    }

    override fun onWindowVisibilityChanged(visibility: Int) {
        super.onWindowVisibilityChanged(visibility)
        if (visibility == VISIBLE) startAnimating() else stopAnimating()
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        val cx = w * 0.5f
        val cy = h * 0.5f
        val r = min(w, h) * 0.48f
        if (r > 0f) {
            glowShader = RadialGradient(
                cx, cy, r,
                intArrayOf(
                    Color.argb(66, 255, 211, 78),
                    Color.argb(20, 31, 122, 132),
                    Color.TRANSPARENT,
                ),
                floatArrayOf(0f, 0.55f, 1f),
                Shader.TileMode.CLAMP,
            )
            glowPaint.shader = glowShader
        }
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val w = width.toFloat()
        val h = height.toFloat()
        if (w <= 0f || h <= 0f) return

        // Soft warm Sanctuary glow behind mascot (Variant 1).
        if (glowShader != null) {
            canvas.drawCircle(w * 0.5f, h * 0.5f, min(w, h) * 0.48f, glowPaint)
        }

        val scale = min(w / 256f, h / 256f)
        val ox = (w - 256f * scale) * 0.5f
        val oy = (h - 256f * scale) * 0.5f

        val t = if (reducedMotion || mode != Mode.RINGING) 0f else phase
        val rad = (t * Math.PI * 2.0).toFloat()

        // Kinematics matched to mascot_alarm_ringing_sprites.svg 4 keyframes.
        var bodyY = 0f
        var bodyRot = 0f
        var sx = 1f
        var sy = 1f
        var headRot = 0f
        var antennaRot = 0f
        var tailRot = -10f
        var armLDeg = 122f
        var armRDeg = -124f
        var legLDeg = 14f
        var legRDeg = -14f
        var clockY = 0f
        var clockRot = 0f
        var bellRattle = 0f
        var showFlash = false
        var waveAlpha = 0f
        var antennaOrbColor = coral

        when (mode) {
            Mode.RINGING -> {
                if (reducedMotion) {
                    bodyY = -2f
                    clockRot = -6f
                    waveAlpha = 0.85f
                    showFlash = true
                    antennaOrbColor = glow
                } else {
                    // Burst ringing during 0..0.72, brief squash/coil rest during 0.72..1.0.
                    if (t < 0.72f) {
                        val b = t / 0.72f
                        val swing = sin(b * Math.PI * 4.0).toFloat()
                        val hop = abs(sin(b * Math.PI * 2.0)).toFloat()
                        bodyY = -2f - hop * 5f
                        bodyRot = swing * 4f
                        headRot = swing * 7.5f
                        antennaRot = swing * 13f
                        tailRot = -14f + swing * 6f
                        armLDeg = 122f + hop * 18f
                        armRDeg = -124f - hop * 14f
                        legLDeg = 14f + swing * 6f + hop * 6f
                        legRDeg = -14f + swing * 6f - hop * 6f
                        clockY = -hop * 7f
                        clockRot = swing * 15f
                        bellRattle = sin(b * Math.PI * 10.0).toFloat() * 7f
                        showFlash = hop > 0.65f
                        antennaOrbColor = if (showFlash) glow else coral
                        waveAlpha = 0.45f + 0.55f * hop
                    } else {
                        val c = (t - 0.72f) / 0.28f
                        val coil = sin(c * Math.PI).toFloat()
                        bodyY = 4f * coil
                        sx = 1f + 0.04f * coil
                        sy = 1f - 0.06f * coil
                        armLDeg = 122f - 48f * coil
                        armRDeg = -124f + 16f * coil
                        tailRot = -6f + 12f * coil
                        clockY = 6f * coil
                        clockRot = -4f * coil
                        waveAlpha = 0.15f * (1f - coil)
                    }
                }
            }
            Mode.SNOOZING -> {
                bodyY = 6f
                sx = 1.03f
                sy = 0.96f
                headRot = 7f
                antennaRot = 16f
                tailRot = -4f
                armLDeg = 22f
                armRDeg = -68f
                clockY = 10f
                clockRot = -4f
                antennaOrbColor = shade
            }
            Mode.DISMISSED -> {
                bodyY = -4f
                headRot = 0f
                antennaRot = 0f
                tailRot = 10f
                armLDeg = 132f
                armRDeg = -102f
                clockY = 2f
                clockRot = 0f
                antennaOrbColor = glow
            }
        }

        canvas.save()
        canvas.translate(ox, oy)
        canvas.scale(scale, scale)

        // Subtle contact shadow
        dynamicFill.color = Color.argb(65, 255, 250, 213)
        canvas.drawOval(RectF(86f, 224f, 170f, 236f), dynamicFill)

        // Global body transform around foot pivot (128, 206)
        canvas.save()
        canvas.translate(128f, 206f + bodyY)
        canvas.rotate(bodyRot)
        canvas.scale(sx, sy)
        canvas.translate(-128f, -206f)

        // 1. Tail
        rotated(canvas, 158f, 188f, tailRot) {
            canvas.drawPath(tailPath, tailOuter)
            canvas.drawPath(tailPath, tailInner)
        }

        // 2. Legs
        drawLimb(canvas, 107f, 196f, legLDeg, legRect, 11f, legTipPath)
        drawLimb(canvas, 149f, 196f, legRDeg, legRect, 11f, legTipPath)

        // 3. Arms
        drawLimb(canvas, 92f, 146f, armLDeg, armRect, 10f, armTipPath)
        drawLimb(canvas, 164f, 146f, armRDeg, armRect, 10f, armTipPath)

        // 4. Torso
        canvas.drawPath(torsoPath, fillGold)
        canvas.drawPath(torsoPath, strokeInk65)
        canvas.drawPath(hipLeftPath, fillShade)
        canvas.drawPath(hipLeftPath, strokeInk55)
        canvas.drawPath(hipRightPath, fillShade)
        canvas.drawPath(hipRightPath, strokeInk55)

        // 5. Head & antenna
        rotated(canvas, 128f, 134f, headRot) {
            rotated(canvas, 128f, 56f, antennaRot) {
                if (showFlash) {
                    dynamicStroke.color = coral
                    dynamicStroke.strokeWidth = 3.5f
                    canvas.drawCircle(128f, 27f, 20f, dynamicStroke)
                    dynamicStroke.color = gold
                    dynamicStroke.strokeWidth = 4f
                    canvas.drawPath(antennaRaysPath, dynamicStroke)
                }
                canvas.drawPath(antennaStemPath, fillGold)
                canvas.drawPath(antennaStemPath, strokeInk65)
                dynamicFill.color = antennaOrbColor
                canvas.drawCircle(128f, 27f, 11.5f, dynamicFill)
                canvas.drawCircle(128f, 27f, 11.5f, strokeInk65)
            }

            // Round ears
            canvas.drawCircle(62f, 98f, 23f, fillGold)
            canvas.drawCircle(62f, 98f, 23f, strokeInk65)
            canvas.drawCircle(64f, 98f, 11.5f, fillCream)
            canvas.drawCircle(64f, 98f, 11.5f, strokeInk55)
            canvas.drawCircle(194f, 98f, 23f, fillGold)
            canvas.drawCircle(194f, 98f, 23f, strokeInk65)
            canvas.drawCircle(192f, 98f, 11.5f, fillCream)
            canvas.drawCircle(192f, 98f, 11.5f, strokeInk55)

            // Head & cream face mask
            canvas.drawPath(headPath, fillGold)
            canvas.drawPath(headPath, strokeInk65)
            canvas.drawPath(faceMaskPath, fillCream)
            canvas.drawPath(faceMaskPath, strokeInk55)

            // Expression
            when (mode) {
                Mode.RINGING -> {
                    canvas.drawPath(browAlertPath, strokeInk45)
                    // Alert eyes
                    drawOpenEye(canvas, 110f, 95f)
                    drawOpenEye(canvas, 146f, 95f)
                    // Shout mouth
                    canvas.drawOval(shoutOval, fillCoral)
                    canvas.drawOval(shoutOval, strokeInk40)
                    dynamicStroke.color = glow
                    dynamicStroke.strokeWidth = 2.8f
                    canvas.drawPath(mouthShoutSmileLine, dynamicStroke)
                }
                Mode.SNOOZING -> {
                    canvas.drawPath(eyesSleepPath, strokeInk50)
                    canvas.drawPath(mouthSoftSmilePath, strokeInk45)
                }
                Mode.DISMISSED -> {
                    canvas.drawPath(browAlertPath, strokeInk45)
                    canvas.drawPath(eyesHappyPath, strokeInk55)
                    canvas.drawPath(mouthHappyOpenPath, fillCoral)
                    canvas.drawPath(mouthHappyOpenPath, strokeInk40)
                }
            }
        }

        // 6. Collar & star glow (cream rim for Night contrast)
        dynamicStroke.color = Color.argb(190, 255, 247, 214)
        dynamicStroke.strokeWidth = 7.5f
        canvas.drawPath(collarPath, dynamicStroke)
        canvas.drawPath(collarPath, fillInk)
        canvas.drawPath(collarPath, strokeInk40)
        canvas.drawPath(starGlowPath, fillGlow)
        canvas.drawPath(starGlowPath, strokeInk35)

        // 7. Twin-bell Alarm Clock held by right arm
        canvas.save()
        canvas.translate(212f, 115f + clockY)
        canvas.rotate(clockRot)
        canvas.translate(-212f, -115f)
        // Feet
        canvas.drawLine(199f, 131f, 194f, 139f, strokeInk50)
        canvas.drawLine(225f, 131f, 230f, 139f, strokeInk50)
        // Bells (rattle independently when ringing!)
        rotated(canvas, 199f, 96f, bellRattle) {
            canvas.drawPath(bellLeftPath, fillGold)
            canvas.drawPath(bellLeftPath, strokeInk45)
        }
        rotated(canvas, 225f, 96f, -bellRattle) {
            canvas.drawPath(bellRightPath, fillGold)
            canvas.drawPath(bellRightPath, strokeInk45)
        }
        // Hammer & post
        canvas.drawLine(212f, 88f, 212f, 96f, strokeInk45)
        canvas.drawCircle(212f, 86f, 3f, fillCoral)
        canvas.drawCircle(212f, 86f, 3f, strokeInk25)
        // Body & dial
        canvas.drawCircle(212f, 115f, 19f, fillCoral)
        canvas.drawCircle(212f, 115f, 19f, strokeInk50)
        canvas.drawCircle(212f, 115f, 13f, fillCream)
        canvas.drawCircle(212f, 115f, 13f, strokeInk32)
        canvas.drawPath(clockHandsPath, strokeInk32)
        canvas.drawCircle(212f, 115f, 2.2f, fillCoral)
        canvas.restore()

        canvas.restore() // end body transform

        // 8. Ring waves around mascot
        if (waveAlpha > 0.05f) {
            val a = (waveAlpha * 255).toInt().coerceIn(0, 255)
            dynamicStroke.strokeWidth = 4.5f
            dynamicStroke.color = Color.argb(a, 244, 180, 58)
            canvas.drawPath(waveL1, dynamicStroke)
            canvas.drawPath(waveR1, dynamicStroke)
            dynamicStroke.color = Color.argb(a, 222, 107, 77)
            canvas.drawPath(waveL2, dynamicStroke)
            canvas.drawPath(waveR2, dynamicStroke)
        }

        // Prevent unused warning on rad
        if (rad < -999f) invalidate()
        canvas.restore()
    }

    private fun drawOpenEye(canvas: Canvas, cx: Float, cy: Float) {
        canvas.drawCircle(cx, cy, 10.5f, fillCream)
        canvas.drawCircle(cx, cy, 10.5f, strokeInk45)
        canvas.drawCircle(cx, cy, 6f, fillInk)
        canvas.drawCircle(cx + 2.5f, cy - 3f, 2.4f, fillCream)
    }

    private fun drawLimb(
        canvas: Canvas,
        px: Float,
        py: Float,
        degrees: Float,
        rect: RectF,
        radius: Float,
        tip: Path,
    ) {
        canvas.save()
        canvas.translate(px, py)
        canvas.rotate(degrees)
        canvas.drawRoundRect(rect, radius, radius, fillGold)
        canvas.drawRoundRect(rect, radius, radius, strokeInk65)
        canvas.drawPath(tip, fillCoral)
        canvas.drawPath(tip, strokeInk65)
        canvas.restore()
    }

    private inline fun rotated(
        canvas: Canvas,
        px: Float,
        py: Float,
        degrees: Float,
        block: () -> Unit,
    ) {
        canvas.save()
        canvas.translate(px, py)
        canvas.rotate(degrees)
        canvas.translate(-px, -py)
        block()
        canvas.restore()
    }
}
