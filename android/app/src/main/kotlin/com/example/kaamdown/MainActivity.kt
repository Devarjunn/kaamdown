package com.example.kaamdown

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var speech: DeviceSpeech? = null
    private var reminders: DeviceReminders? = null
    private var auth: DeviceAuth? = null
    private var sessions: SessionVault? = null
    private var photos: DevicePhotos? = null
    private var shake: DeviceShake? = null
    private var network: DeviceNetwork? = null
    private var localDb: DeviceLocalDb? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val clock = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kaamdown/clock")
        ReminderReceiver.onClockChanged = { clock.invokeMethod("changed", null) }
        speech = DeviceSpeech(this, flutterEngine.dartExecutor.binaryMessenger)
        reminders = DeviceReminders(this, flutterEngine.dartExecutor.binaryMessenger)
        auth = DeviceAuth(this, flutterEngine.dartExecutor.binaryMessenger)
        sessions = SessionVault(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        photos = DevicePhotos(this, flutterEngine.dartExecutor.binaryMessenger)
        shake = DeviceShake(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        network = DeviceNetwork(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        localDb = DeviceLocalDb(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        auth?.accept(intent)
    }

    override fun onNewIntent(intent: Intent) {
        auth?.accept(intent)
        super.onNewIntent(intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (photos?.onActivityResult(requestCode, resultCode, data) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        if (requestCode == DeviceSpeech.REQUEST_AUDIO) {
            speech?.permissionResult(grantResults)
        } else if (requestCode == DeviceReminders.REQUEST_NOTIFICATIONS) {
            reminders?.permissionResult()
        } else {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    override fun onStop() {
        speech?.cancel()
        shake?.stopListening()
        network?.stopListening()
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        ReminderReceiver.onClockChanged = null
        localDb?.dispose()
        localDb = null
        network?.dispose()
        network = null
        shake?.dispose()
        shake = null
        photos?.dispose()
        photos = null
        sessions?.dispose()
        sessions = null
        auth?.dispose()
        auth = null
        reminders?.dispose()
        reminders = null
        speech?.dispose()
        speech = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
