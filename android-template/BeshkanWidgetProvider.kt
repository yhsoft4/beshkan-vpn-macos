package com.beshkan.beshkan_vpn_client

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.widget.RemoteViews

/**
 * Home-screen widget: the Beshkan icon, the connection state (and the server while connected) and one button.
 * Tapping it opens the app; when disconnected it also asks the app to connect to the selected server (the same
 * auto-connect flag the Quick Settings tile uses).
 */
class BeshkanWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val views = build(context)
        for (id in appWidgetIds) appWidgetManager.updateAppWidget(id, views)
    }

    companion object {
        /** Redraws every placed widget (called by MainActivity whenever the connection state changes). */
        fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, BeshkanWidgetProvider::class.java))
            if (ids.isEmpty()) return
            val views = build(context)
            for (id in ids) manager.updateAppWidget(id, views)
        }

        private fun build(context: Context): RemoteViews {
            val connected = BeshkanVpnState.isConnected(context)
            val server = BeshkanVpnState.serverName(context)
            val views = RemoteViews(context.packageName, R.layout.beshkan_widget)
            views.setTextViewText(R.id.widget_title, "بشکن وی‌پی‌ان")
            if (connected) {
                views.setInt(R.id.widget_root, "setBackgroundResource", R.drawable.beshkan_widget_bg_on)
                views.setTextViewText(R.id.widget_status, if (server.isNotEmpty()) "متصل • $server" else "متصل")
                views.setTextViewText(R.id.widget_button, "مشاهده")
                views.setInt(R.id.widget_button, "setBackgroundResource", R.drawable.beshkan_widget_btn_off)
                views.setTextColor(R.id.widget_button, Color.WHITE)
            } else {
                views.setInt(R.id.widget_root, "setBackgroundResource", R.drawable.beshkan_widget_bg_off)
                views.setTextViewText(R.id.widget_status, "قطع • برای اتصال لمس کنید")
                views.setTextViewText(R.id.widget_button, "اتصال")
                views.setInt(R.id.widget_button, "setBackgroundResource", R.drawable.beshkan_widget_btn_on)
                views.setTextColor(R.id.widget_button, Color.parseColor("#211710"))
            }
            val launch = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                if (!connected) putExtra(MainActivity.EXTRA_AUTO_CONNECT, true)
            }
            val pending = PendingIntent.getActivity(context, 1, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            views.setOnClickPendingIntent(R.id.widget_root, pending)
            return views
        }
    }
}
