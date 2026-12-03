package com.justinx.halo

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Keeps HALO running with the screen off, and owns the "live" notification.
 * The notification asks to be promoted to an Android 16 Live Update, which is what
 * ColorOS 16 can show in Fluid Cloud (its dynamic island) and the status-bar chip.
 */
class HaloService : Service() {
    companion object {
        private const val CH = "halo_live"
        const val ID = 7

        fun build(ctx: Context, title: String, text: String, progress: Int, chip: String?): Notification {
            val nm = ctx.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CH) == null) {
                nm.createNotificationChannel(NotificationChannel(CH, "HALO live status", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    setSound(null, null); enableVibration(false); setShowBadge(false)
                })
            }
            val open = PendingIntent.getActivity(ctx, 0,
                Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE)
            val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, CH) else Notification.Builder(ctx)
            b.setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(text)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(open)
                .setCategory(if (progress in 0..100) Notification.CATEGORY_PROGRESS else Notification.CATEGORY_STATUS)
            if (progress in 0..100) b.setProgress(100, progress, false)
            // Android 16 Live Update request (Notification.EXTRA_REQUEST_PROMOTED_ONGOING).
            b.extras.putBoolean("android.requestPromotedOngoing", true)
            // Short text shown in the status-bar chip / island (API 36, called by name so older SDKs compile).
            if (chip != null && Build.VERSION.SDK_INT >= 36) {
                try { Notification.Builder::class.java.getMethod("setShortCriticalText", String::class.java).invoke(b, chip) } catch (_: Throwable) {}
            }
            return b.build()
        }

        fun update(ctx: Context, title: String, text: String, progress: Int, chip: String?) {
            ctx.getSystemService(NotificationManager::class.java).notify(ID, build(ctx, title, text, progress, chip))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = build(this, "HALO", "Keeping your devices connected", -1, null)
        if (Build.VERSION.SDK_INT >= 29) startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        else startForeground(ID, n)
        return START_STICKY
    }
}
