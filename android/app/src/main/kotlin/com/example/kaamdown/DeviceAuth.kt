package com.example.kaamdown

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Forward only one-time codes. The SDK checks each against the locally started flow. */
class DeviceAuth(context: Context, messenger: BinaryMessenger) : EventChannel.StreamHandler {
    private val links = EventChannel(messenger, "kaamdown/auth/links")
    private val storage = MethodChannel(messenger, "kaamdown/auth/verifier")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val file = AtomicFile(File(context.noBackupFilesDir, "hosted-pkce"))
    private var events: EventChannel.EventSink? = null
    private var pending: String? = null

    init {
        links.setStreamHandler(this)
        storage.setMethodCallHandler { call, reply ->
            worker.execute {
                try {
                    val value = when (call.method) {
                        "read" -> readVerifier()
                        "save" -> {
                            saveVerifier(call.arguments as String)
                            null
                        }
                        "clear" -> {
                            file.delete()
                            null
                        }
                        else -> {
                            main.post { reply.notImplemented() }
                            return@execute
                        }
                    }
                    main.post { reply.success(value) }
                } catch (_: Exception) {
                    main.post { reply.error("storage", "Email verification unavailable.", null) }
                }
            }
        }
    }

    private fun saveVerifier(verifier: String) {
        val stream = file.startWrite()
        try {
            stream.write(verifier.toByteArray())
            file.finishWrite(stream)
        } catch (failure: Exception) {
            file.failWrite(stream)
            throw failure
        }
    }

    private fun readVerifier(): String? {
        if (!file.baseFile.exists()) return null
        val age = System.currentTimeMillis() - file.baseFile.lastModified()
        if (age !in 0L..86_400_000L) {
            file.delete()
            return null
        }
        return file.readFully().toString(Charsets.UTF_8)
    }

    fun accept(intent: Intent) {
        val uri = intent.data ?: return
        if (intent.action != Intent.ACTION_VIEW ||
            uri.scheme != "kaamdown.egjzqcrcmldgcfmzgkuv" ||
            uri.encodedAuthority != "auth" || uri.encodedPath != "/callback") return
        intent.data = null

        // Never forward error details, fragments, tokens or duplicate parameters.
        val code = if (uri.encodedQuery.orEmpty().length <= 1024 &&
            uri.fragment.isNullOrEmpty() && uri.queryParameterNames == setOf("code")) {
            uri.getQueryParameters("code").singleOrNull()
                ?.takeIf { it.matches(Regex("[A-Za-z0-9_-]{1,512}")) }
        } else null
        val sink = events
        if (sink == null) pending = code.orEmpty() else sink.success(code.orEmpty())
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        events = sink
        pending?.let { sink.success(it) }
        pending = null
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    fun dispose() {
        links.setStreamHandler(null)
        storage.setMethodCallHandler(null)
        events = null
        pending = null
        worker.shutdown()
    }
}
