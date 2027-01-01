package com.example.kaamdown

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.speech.ModelDownloadListener
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Strict on-device speech recognition and Android 13+/14+ language pack bridge.
 * Never falls back to cloud recognition, never persists audio, and never logs transcripts.
 */
class DeviceSpeech(private val activity: Activity, messenger: BinaryMessenger) {
    companion object {
        const val REQUEST_AUDIO = 7105
    }

    private val channel = MethodChannel(messenger, "kaamdown/device_speech")
    private val main = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var recognizer: SpeechRecognizer? = null
    private var supportRecognizer: SpeechRecognizer? = null
    private var downloadRecognizer: SpeechRecognizer? = null
    private var activeLocale: String? = null
    private var finishing = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "listen" -> {
                    val locale = call.argument<String>("locale")
                    listen(locale, result)
                }
                "stop" -> {
                    stop()
                    result.success(null)
                }
                "cancel" -> {
                    cancel()
                    result.success(null)
                }
                "checkSupport" -> checkSupport(call.argument<String>("locale"), result)
                "downloadModel" -> downloadModel(call.argument<String>("locale"), result)
                "openSpeechSettings" -> openSpeechSettings(result)
                "settings" -> {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:" + activity.packageName),
                    )
                    try {
                        activity.startActivity(intent)
                        result.success(null)
                    } catch (_: RuntimeException) {
                        result.error("settings", null, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun speechIntent(locale: String?): Intent {
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
        if (!locale.isNullOrBlank()) {
            intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
            intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, locale)
        }
        return intent
    }

    private fun checkSupport(locale: String?, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 31) {
            result.success(
                mapOf(
                    "supported" to false,
                    "onDeviceAvailable" to false,
                    "apiLevel" to Build.VERSION.SDK_INT,
                    "reason" to "api_below_31",
                ),
            )
            return
        }
        val onDeviceOk = try {
            SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)
        } catch (_: RuntimeException) {
            false
        }
        if (!onDeviceOk) {
            result.success(
                mapOf(
                    "supported" to false,
                    "onDeviceAvailable" to false,
                    "apiLevel" to Build.VERSION.SDK_INT,
                    "reason" to "on_device_unavailable",
                ),
            )
            return
        }
        if (Build.VERSION.SDK_INT < 33) {
            result.success(
                mapOf(
                    "supported" to false,
                    "onDeviceAvailable" to true,
                    "apiLevel" to Build.VERSION.SDK_INT,
                    "reason" to "api_31_32",
                ),
            )
            return
        }
        try {
            runCatching { supportRecognizer?.destroy() }
            val engine = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            supportRecognizer = engine
            var replied = false
            engine.checkRecognitionSupport(
                speechIntent(locale),
                executor,
                object : RecognitionSupportCallback {
                    override fun onSupportResult(support: RecognitionSupport) {
                        main.post {
                            if (replied) return@post
                            replied = true
                            if (supportRecognizer === engine) supportRecognizer = null
                            runCatching { engine.destroy() }
                            result.success(
                                mapOf(
                                    "supported" to true,
                                    "onDeviceAvailable" to true,
                                    "apiLevel" to Build.VERSION.SDK_INT,
                                    "installed" to support.installedOnDeviceLanguages.toList(),
                                    "available" to support.supportedOnDeviceLanguages.toList(),
                                    "pending" to support.pendingOnDeviceLanguages.toList(),
                                    "onlineOnly" to support.onlineLanguages.toList(),
                                ),
                            )
                        }
                    }

                    override fun onError(errorCode: Int) {
                        main.post {
                            if (replied) return@post
                            replied = true
                            if (supportRecognizer === engine) supportRecognizer = null
                            runCatching { engine.destroy() }
                            result.success(
                                mapOf(
                                    "supported" to false,
                                    "onDeviceAvailable" to true,
                                    "apiLevel" to Build.VERSION.SDK_INT,
                                    "reason" to "error_$errorCode",
                                ),
                            )
                        }
                    }
                },
            )
        } catch (_: RuntimeException) {
            result.success(
                mapOf(
                    "supported" to false,
                    "onDeviceAvailable" to onDeviceOk,
                    "apiLevel" to Build.VERSION.SDK_INT,
                    "reason" to "check_failed",
                ),
            )
        }
    }

    private fun downloadModel(locale: String?, result: MethodChannel.Result) {
        if (locale.isNullOrBlank()) {
            result.error("invalid_locale", "Choose a spoken language first.", null)
            return
        }
        if (Build.VERSION.SDK_INT < 33) {
            result.error("unsupported", "Open system speech settings to install language packs.", null)
            return
        }
        try {
            if (!SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)) {
                result.error("unsupported", "On-device speech recognition is unavailable.", null)
                return
            }
            runCatching { downloadRecognizer?.destroy() }
            val engine = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            downloadRecognizer = engine
            val intent = speechIntent(locale)
            if (Build.VERSION.SDK_INT >= 34) {
                var replied = false
                engine.triggerModelDownload(
                    intent,
                    executor,
                    object : ModelDownloadListener {
                        override fun onProgress(completedPercent: Int) {
                            main.post {
                                channel.invokeMethod(
                                    "downloadProgress",
                                    mapOf(
                                        "locale" to locale,
                                        "percent" to completedPercent.coerceIn(0, 100),
                                    ),
                                )
                            }
                        }

                        override fun onSuccess() {
                            main.post {
                                if (downloadRecognizer === engine) downloadRecognizer = null
                                runCatching { engine.destroy() }
                                channel.invokeMethod("downloadSuccess", mapOf("locale" to locale))
                                if (!replied) {
                                    replied = true
                                    result.success(mapOf("status" to "installed", "locale" to locale))
                                }
                            }
                        }

                        override fun onScheduled() {
                            main.post {
                                if (downloadRecognizer === engine) downloadRecognizer = null
                                runCatching { engine.destroy() }
                                channel.invokeMethod("downloadScheduled", mapOf("locale" to locale))
                                if (!replied) {
                                    replied = true
                                    result.success(mapOf("status" to "scheduled", "locale" to locale))
                                }
                            }
                        }

                        override fun onError(error: Int) {
                            main.post {
                                if (downloadRecognizer === engine) downloadRecognizer = null
                                runCatching { engine.destroy() }
                                channel.invokeMethod(
                                    "downloadError",
                                    mapOf("locale" to locale, "error" to error),
                                )
                                if (!replied) {
                                    replied = true
                                    result.error("download_failed", "Language pack download failed ($error).", null)
                                }
                            }
                        }
                    },
                )
            } else {
                // Android 13 (API 33): triggers system download without progress callbacks.
                engine.triggerModelDownload(intent)
                if (downloadRecognizer === engine) downloadRecognizer = null
                runCatching { engine.destroy() }
                result.success(mapOf("status" to "scheduled_no_progress", "locale" to locale))
            }
        } catch (_: RuntimeException) {
            result.error("download_failed", "Could not start language pack download.", null)
        }
    }

    private fun openSpeechSettings(result: MethodChannel.Result) {
        val candidates = listOf(
            Intent(Settings.ACTION_VOICE_INPUT_SETTINGS),
            Intent("com.android.settings.TTS_SETTINGS"),
            Intent(Settings.ACTION_LOCALE_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (intent in candidates) {
            try {
                activity.startActivity(intent)
                result.success(null)
                return
            } catch (_: RuntimeException) {
                // Try next supported settings screen.
            }
        }
        result.error("settings", "Could not open speech settings.", null)
    }

    private fun listen(locale: String?, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", null, null)
            return
        }
        pending = result
        activeLocale = locale
        try {
            when {
                Build.VERSION.SDK_INT < 31 ||
                    !SpeechRecognizer.isOnDeviceRecognitionAvailable(activity) -> finish("unavailable")
                activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
                    PackageManager.PERMISSION_GRANTED ->
                    activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST_AUDIO)
                else -> begin(locale)
            }
        } catch (_: RuntimeException) {
            finish("unavailable")
        }
    }

    fun permissionResult(results: IntArray) {
        if (pending == null || recognizer != null) return
        if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED) begin(activeLocale)
        else finish("denied")
    }

    private fun begin(locale: String?) {
        if (Build.VERSION.SDK_INT < 31) return finish("unavailable")
        try {
            val engine = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            recognizer = engine
            finishing = false
            engine.setRecognitionListener(Listener(engine))
            val intent = speechIntent(locale)
            main.postDelayed({ finish("unavailable") }, 15000L)
            engine.startListening(intent)
        } catch (_: SecurityException) {
            finish("denied")
        } catch (_: RuntimeException) {
            finish("unavailable")
        }
    }

    private inner class Listener(val engine: SpeechRecognizer) : RecognitionListener {
        private var lastSample = 0L

        override fun onReadyForSpeech(params: Bundle?) {
            if (recognizer !== engine || finishing) return
            main.removeCallbacksAndMessages(null)
            main.postDelayed({ stop() }, 120000L)
            channel.invokeMethod("ready", null)
        }

        override fun onRmsChanged(rmsdB: Float) {
            val now = SystemClock.elapsedRealtime()
            if (recognizer !== engine || finishing || now - lastSample < 90 || !rmsdB.isFinite()) return
            lastSample = now
            channel.invokeMethod("level", rmsdB.toDouble())
        }

        override fun onPartialResults(partialResults: Bundle?) {
            if (recognizer !== engine || finishing) return
            val partial = partialResults
                ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                ?.firstOrNull()
                ?.trim()
            if (!partial.isNullOrEmpty()) {
                channel.invokeMethod("partial", partial)
            }
        }

        override fun onEndOfSpeech() {
            if (recognizer === engine) awaitResult()
        }

        override fun onResults(results: Bundle?) {
            if (recognizer !== engine) return
            val words = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                ?.firstOrNull()?.trim()
            if (words.isNullOrEmpty()) finish("unclear") else finish(null, words)
        }

        override fun onError(error: Int) {
            if (recognizer !== engine) return
            finish(
                when (error) {
                    SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "denied"
                    SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED -> "language_unsupported"
                    SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "language_missing"
                    SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "unclear"
                    else -> "unavailable"
                },
            )
        }

        override fun onBeginningOfSpeech() {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEvent(eventType: Int, params: Bundle?) {}
    }

    private fun awaitResult() {
        if (finishing) return
        finishing = true
        channel.invokeMethod("processing", null)
        main.removeCallbacksAndMessages(null)
        main.postDelayed({ finish("unclear") }, 10000L)
    }

    private fun stop() {
        val engine = recognizer ?: return
        if (finishing) return
        awaitResult()
        try {
            engine.stopListening()
        } catch (_: RuntimeException) {
            finish("unclear")
        }
    }

    private fun finish(error: String?, text: String? = null) {
        val result = pending ?: return
        pending = null
        main.removeCallbacksAndMessages(null)
        val engine = recognizer
        recognizer = null
        if (error != null) runCatching { engine?.cancel() }
        runCatching { engine?.destroy() }
        if (error == null) result.success(text) else result.error(error, null, null)
    }

    fun cancel() = finish("cancelled")

    fun dispose() {
        cancel()
        runCatching { supportRecognizer?.destroy() }
        supportRecognizer = null
        runCatching { downloadRecognizer?.destroy() }
        downloadRecognizer = null
        executor.shutdownNow()
        channel.setMethodCallHandler(null)
    }
}
