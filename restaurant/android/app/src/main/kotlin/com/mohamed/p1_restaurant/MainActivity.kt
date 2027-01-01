package com.mohamed.p1_restaurant

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mohamed.p1/external")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "openUrl" -> {
                            val url = call.argument<String>("url") ?: ""
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        }
                        "dialPhone" -> {
                            val phone = call.argument<String>("phone") ?: ""
                            val intent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:$phone"))
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("INTENT_ERROR", e.message, null)
                }
            }

        // Urgent order alerts: native notification channel, no plugin.
        // Payload carries only the order id — never PIN or phone.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.mohamed.p1/notifications")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "requestNotificationPermission" -> {
                            if (Build.VERSION.SDK_INT >= 33 &&
                                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                            ) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4711)
                                result.success(false)
                            } else {
                                result.success(true)
                            }
                        }
                        "showUrgentNotification" -> {
                            val title = call.argument<String>("title") ?: "قدورة"
                            val body = call.argument<String>("body") ?: ""
                            val orderId = call.argument<String>("orderId") ?: ""
                            showUrgentNotification(title, body, orderId)
                            result.success(true)
                        }
                        "startOrderAlert" -> {
                            val title = call.argument<String>("title") ?: "قدورة — طلب جديد"
                            val body = call.argument<String>("body") ?: ""
                            OrderAlertService.start(this, title, body)
                            result.success(true)
                        }
                        "stopOrderAlert" -> {
                            OrderAlertService.stop(this)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("NOTIFICATION_ERROR", e.message, null)
                }
            }
    }

    private fun showUrgentNotification(title: String, body: String, orderId: String) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "qadora_urgent_orders"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "طلبات قدورة العاجلة",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "تنبيهات الطلبات الجديدة والجاهزة وتغيرات الحالة"
                enableVibration(true)
            }
            manager.createNotificationChannel(channel)
        }
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("orderId", orderId)
        }
        val pending = PendingIntent.getActivity(
            this,
            orderId.hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setSmallIcon(R.drawable.ic_stat_qadora)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setPriority(Notification.PRIORITY_HIGH)
            .setCategory(Notification.CATEGORY_CALL)
            .setAutoCancel(true)
            .setContentIntent(pending)
            .build()
        val id = if (orderId.isEmpty()) (System.currentTimeMillis() % 100000).toInt() else orderId.hashCode()
        manager.notify(id, notification)
    }
}