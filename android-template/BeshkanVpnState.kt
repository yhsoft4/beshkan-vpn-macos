package com.beshkan.beshkan_vpn_client

import android.app.ActivityManager
import android.content.Context

/**
 * What the Quick Settings tile and the home-screen widget show. The Dart side mirrors the connection into
 * SharedPreferences on every change, but that flag alone goes stale (the app is swiped away or the tunnel is
 * revoked while it says "connected"), so it only counts while this app's own VPN/core service is really running.
 */
object BeshkanVpnState {
    fun isConnected(context: Context): Boolean {
        val prefs = context.getSharedPreferences(MainActivity.TILE_PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(MainActivity.PREF_VPN_CONNECTED, false)) return false
        if (ownVpnServiceRunning(context)) return true
        // Stale flag: heal it so the next look (and the widget) starts from the truth.
        prefs.edit().putBoolean(MainActivity.PREF_VPN_CONNECTED, false).apply()
        return false
    }

    fun serverName(context: Context): String =
        context.getSharedPreferences(MainActivity.TILE_PREFS, Context.MODE_PRIVATE)
            .getString(MainActivity.PREF_SERVER_NAME, "") ?: ""

    @Suppress("DEPRECATION")
    private fun ownVpnServiceRunning(context: Context): Boolean {
        return try {
            val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            manager.getRunningServices(Int.MAX_VALUE).any { info ->
                val name = info.service.className.lowercase()
                info.service.packageName == context.packageName &&
                    (name.contains("vpn") || name.contains("v2ray") || name.contains("xray"))
            }
        } catch (_: Exception) {
            true // cannot tell: trust the flag rather than showing "disconnected" while connected
        }
    }
}
