package com.example.kaamdown

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/**
 * Lightweight ConnectivityManager listener registered only while Flutter listens.
 * Posts "online" / "offline" events on the main looper; zero polling or background drain.
 */
class DeviceNetwork(context: Context, messenger: BinaryMessenger) :
    EventChannel.StreamHandler {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val manager =
        context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
    private val channel = EventChannel(messenger, "kaamdown/network")
    private var sink: EventChannel.EventSink? = null
    private var registered = false

    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            emit("online")
        }

        override fun onLost(network: Network) {
            // Delay slightly to avoid flapping during Wi-Fi <-> cellular handoff.
            mainHandler.postDelayed({ emit(if (isOnline()) "online" else "offline") }, 250L)
        }

        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
            val validated = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            emit(if (validated) "online" else "offline")
        }
    }

    init {
        channel.setStreamHandler(this)
    }

    private fun isOnline(): Boolean {
        val active = manager?.activeNetwork ?: return false
        val caps = manager.getNetworkCapabilities(active) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    }

    private fun emit(state: String) {
        mainHandler.post { sink?.success(state) }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        val cm = manager ?: return
        emit(if (isOnline()) "online" else "offline")
        try {
            cm.registerDefaultNetworkCallback(callback)
            registered = true
        } catch (_: SecurityException) {
            // Gracefully skip if permission is unavailable.
        }
    }

    override fun onCancel(arguments: Any?) {
        stopListening()
        sink = null
    }

    fun stopListening() {
        if (!registered) return
        try {
            manager?.unregisterNetworkCallback(callback)
        } catch (_: IllegalArgumentException) {
            // Already unregistered.
        } finally {
            registered = false
        }
    }

    fun dispose() {
        stopListening()
        mainHandler.removeCallbacksAndMessages(null)
        sink = null
        channel.setStreamHandler(null)
    }
}
