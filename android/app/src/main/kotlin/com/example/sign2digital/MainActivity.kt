package com.example.sign2digital

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelId = "sign2digital_alerts"
    private val bridgeName = "sign2digital/notification_alerts"
    private var bridge: MethodChannel? = null

    private fun notificationManager() =
        getSystemService(NOTIFICATION_SERVICE) as NotificationManager

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(channelId, "Sign2Digital notifications",
                NotificationManager.IMPORTANCE_HIGH)
            val attributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            channel.setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION), attributes)
            channel.enableVibration(true)
            channel.setShowBadge(true)
            notificationManager().createNotificationChannel(channel)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensureChannel()
        bridge = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, bridgeName)
        bridge?.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeInitial" -> result.success(takeAlert(intent))
                "show" -> {
                    val company = call.argument<String>("company_id")
                    val id = call.argument<String>("notification_id")
                    if (company?.toLongOrNull()?.let { it > 0 } != true ||
                        id?.toLongOrNull()?.let { it > 0 } != true) {
                        result.error("invalid", "Invalid notification", null)
                    } else {
                        showAlert(company!!, id!!, call.argument<String>("title") ?: "Sign2Digital",
                            call.argument<String>("body") ?: "")
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun takeAlert(source: Intent?): Map<String, String>? {
        val company = source?.getStringExtra("s2d_alert_company") ?: return null
        val id = source.getStringExtra("s2d_alert_id") ?: return null
        source.removeExtra("s2d_alert_company")
        source.removeExtra("s2d_alert_id")
        return mapOf("company_id" to company, "notification_id" to id)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val channel = bridge ?: return
        takeAlert(intent)?.let { channel.invokeMethod("open", it) }
    }

    @Suppress("DEPRECATION")
    private fun showAlert(company: String, id: String, title: String, body: String) {
        val manager = notificationManager()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && !manager.areNotificationsEnabled()) return
        ensureChannel()
        val tag = "s2d:$company:$id"
        val target = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("s2d_alert_company", company).putExtra("s2d_alert_id", id)
        val pending = PendingIntent.getActivity(this, tag.hashCode(), target,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            Notification.Builder(this, channelId) else Notification.Builder(this)
                .setDefaults(Notification.DEFAULT_SOUND or Notification.DEFAULT_VIBRATE)
                .setPriority(Notification.PRIORITY_HIGH)
        val notification = builder.setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title).setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(pending).setAutoCancel(true).build()
        manager.notify(tag, 1, notification)
    }
}
