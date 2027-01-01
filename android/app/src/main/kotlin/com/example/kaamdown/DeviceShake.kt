package com.example.kaamdown

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import kotlin.math.sqrt

/**
 * Lightweight accelerometer shake detector registered only while Flutter
 * listens (e.g. when the Menu sheet is open). Zero battery drain otherwise.
 */
class DeviceShake(context: Context, messenger: BinaryMessenger) :
    EventChannel.StreamHandler, SensorEventListener {

    private val sensorManager =
        context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val accelerometer = sensorManager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    private val channel = EventChannel(messenger, "kaamdown/shake")
    private var sink: EventChannel.EventSink? = null
    private var lastTriggerMs = 0L

    init {
        channel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        val sensor = accelerometer ?: return
        sensorManager?.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI)
    }

    override fun onCancel(arguments: Any?) {
        stopListening()
        sink = null
    }

    override fun onSensorChanged(event: SensorEvent?) {
        val e = event ?: return
        if (e.values.size < 3) return
        val gX = e.values[0] / SensorManager.GRAVITY_EARTH
        val gY = e.values[1] / SensorManager.GRAVITY_EARTH
        val gZ = e.values[2] / SensorManager.GRAVITY_EARTH
        val gForce = sqrt((gX * gX + gY * gY + gZ * gZ).toDouble())
        if (gForce > 2.35) {
            val now = SystemClock.elapsedRealtime()
            if (now - lastTriggerMs > 1200L) {
                lastTriggerMs = now
                sink?.success("shake")
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    fun stopListening() {
        sensorManager?.unregisterListener(this)
    }

    fun dispose() {
        stopListening()
        sink = null
        channel.setStreamHandler(null)
    }
}
