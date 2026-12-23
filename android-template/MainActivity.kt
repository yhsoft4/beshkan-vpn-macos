package com.beshkan.beshkan_vpn_client

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.service.quicksettings.TileService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Bridges the Quick Settings tile (BeshkanQuickTileService, which has no
 * Flutter engine of its own) to the Dart side. The tile launches this
 * Activity with EXTRA_AUTO_CONNECT=true; Dart either reads that flag once on
 * a cold start (consumeAutoConnectFlag) or, if the app was already running
 * in the background, receives the "autoConnect" call pushed from onNewIntent.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "com.beshkan.beshkan_vpn_client/quicktile"
    private var methodChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumeAutoConnectFlag" -> result.success(consumeAutoConnectFlag())
                "updateConnectionState" -> {
                    val connected = call.argument<Boolean>("connected") ?: false
                    val server = call.argument<String>("server") ?: ""
                    persistConnectionState(connected, server)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    // The tile has no Flutter engine of its own and may be queried while this
    // Activity/the whole app process is dead, so the actual connection state
    // (owned by the Dart side, which is the only place that knows whether the
    // VPN plugin is genuinely connected) is mirrored here on every change --
    // this is the only state the tile can read.
    private fun persistConnectionState(connected: Boolean, server: String) {
        getSharedPreferences(TILE_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(PREF_VPN_CONNECTED, connected)
            .putString(PREF_SERVER_NAME, if (connected) server else "")
            .apply()
        TileService.requestListeningState(
            this,
            ComponentName(this, BeshkanQuickTileService::class.java),
        )
        BeshkanWidgetProvider.refreshAll(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra(EXTRA_AUTO_CONNECT, false)) {
            intent.removeExtra(EXTRA_AUTO_CONNECT)
            methodChannel?.invokeMethod("autoConnect", null)
        }
    }

    private fun consumeAutoConnectFlag(): Boolean {
        val flag = intent?.getBooleanExtra(EXTRA_AUTO_CONNECT, false) ?: false
        if (flag) {
            intent?.removeExtra(EXTRA_AUTO_CONNECT)
        }
        return flag
    }

    companion object {
        const val EXTRA_AUTO_CONNECT = "com.beshkan.beshkan_vpn_client.AUTO_CONNECT"
        const val TILE_PREFS = "beshkan_tile_prefs"
        const val PREF_VPN_CONNECTED = "vpn_connected"
        const val PREF_SERVER_NAME = "vpn_server_name"
    }
}
