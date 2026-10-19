package com.thisstation.this_station

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle

/** Android 16 Live Update; older versions retain the standard ongoing card. */
class RideStatusNotification(private val context: Context) {
    private val manager = context.getSystemService(NotificationManager::class.java)
    private val channelId = "ride_status_v1"
    private val notificationId = 31001
    private val busIcon: Icon by lazy {
        val bitmap = Bitmap.createBitmap(168, 168, Bitmap.Config.ARGB_8888)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = 140f
            textAlign = Paint.Align.CENTER
        }
        val baseline = 84f - (paint.fontMetrics.ascent + paint.fontMetrics.descent) / 2
        Canvas(bitmap).drawText("🚌", 84f, baseline, paint)
        Icon.createWithBitmap(bitmap)
    }

    fun update(data: Map<*, *>) {
        val route = data["route"] as? String ?: return
        val routeColor = (data["color"] as? Number)?.toInt() ?: Color.rgb(0, 127, 104)
        val current = data["current"] as? String ?: return
        val next = data["next"] as? String ?: ""
        val target = data["target"] as? String ?: return
        val label = data["label"] as? String ?: "안내 중"
        val remaining = (data["remaining"] as? Number)?.toInt()?.coerceAtLeast(0) ?: return
        val total = (data["total"] as? Number)?.toInt()?.coerceAtLeast(1) ?: return
        val progress = (data["progress"] as? Number)?.toInt()?.coerceIn(0, total) ?: 0
        val demo = data["demo"] == true
        val warning = data["warning"] as? String
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(channelId, "탑승 중 실시간 안내", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "현재 정류장과 남은 정류장을 상태 표시줄과 잠금 화면에 표시합니다."
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            })
        }
        val open = PendingIntent.getActivity(context, 0,
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channelId) else Notification.Builder(context)
        val title = "${if (demo) "[체험] " else ""}$route · $target 하차"
        val body = warning ?: "$current 근처${if (next.isNotEmpty()) " → 다음 $next" else ""} · ${remaining}정류장 남음"
        builder.setSmallIcon(R.drawable.ic_stat_bus)
            .setContentTitle(title).setContentText(body)
            .setCategory(Notification.CATEGORY_NAVIGATION)
            .setContentIntent(open).setOngoing(true).setOnlyAlertOnce(true)
            .setShowWhen(true).setColor(routeColor)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
        if (Build.VERSION.SDK_INT >= 36) {
            builder.setSmallIcon(busIcon)
                .setLargeIcon(busIcon)
                .setShortCriticalText(label)
                .setStyle(Notification.ProgressStyle()
                    .setProgressSegments(listOf(Notification.ProgressStyle.Segment(100).setColor(routeColor)))
                    .setProgress(progress * 100 / total)
                    .setProgressTrackerIcon(busIcon))
                // SDK 36 supports the promotion extra; the builder method requires 36.1.
                .addExtras(Bundle().apply { putBoolean("android.requestPromotedOngoing", true) })
        } else {
            builder.setStyle(Notification.BigTextStyle().bigText(body))
                .setProgress(total, progress, false)
        }
        manager.notify(notificationId, builder.build())
    }

    fun stop() = manager.cancel(notificationId)
}
