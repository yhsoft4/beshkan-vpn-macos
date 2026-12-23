package com.beshkan.beshkan_vpn_client

import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Quick Settings tile (the pull-down panel next to Wi-Fi/Bluetooth). Tapping
 * it opens the app with an auto-connect flag; MainActivity/Dart decide what
 * to actually do with it (connect to the default server if already logged
 * in, or just open normally to the login screen otherwise). The tile has no
 * Flutter engine of its own, so it can't ask the VPN plugin directly whether
 * it is connected. A system-level check (ConnectivityManager + TRANSPORT_VPN)
 * does not work here: this client's own app process is deliberately excluded
 * from its own tunnel (to avoid routing its own API calls through itself),
 * so from this app's perspective its "active network" never becomes the VPN
 * even while genuinely connected. Instead, MainActivity mirrors the real
 * Dart-side connection state into SharedPreferences on every change, and
 * that is what this tile reads.
 */
class BeshkanQuickTileService : TileService() {
    override fun onClick() {
        super.onClick()
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra(MainActivity.EXTRA_AUTO_CONNECT, true)
        }
        if (Build.VERSION.SDK_INT >= 34) {
            val pendingIntent = PendingIntent.getActivity(
                this,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            startActivityAndCollapse(pendingIntent)
        } else {
            @Suppress("DEPRECATION", "StartActivityAndCollapseDeprecated")
            startActivityAndCollapse(launchIntent)
        }
    }

    override fun onStartListening() {
        super.onStartListening()
        refreshTileState()
    }

    private fun refreshTileState() {
        val tile = qsTile ?: return
        val connected = isVpnActive()
        tile.state = if (connected) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "بشکن وی‌پی‌ان"
        if (Build.VERSION.SDK_INT >= 29) {
            tile.subtitle = if (connected) "متصل" else "قطع"
        }
        tile.updateTile()
    }

    // The mirrored flag is only trusted while the app's own VPN service is really running (see BeshkanVpnState);
    // otherwise a killed app / revoked tunnel would leave the tile lit although nothing is connected.
    private fun isVpnActive(): Boolean = BeshkanVpnState.isConnected(this)
}
