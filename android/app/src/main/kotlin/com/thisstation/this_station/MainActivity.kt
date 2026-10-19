package com.thisstation.this_station

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent
import android.provider.Settings

class MainActivity : FlutterActivity() {
    private var updater: AppUpdater? = null
    override fun onResume() {
        super.onResume()
        updater?.resumePending()
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val updateChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "thisstation/app_update")
        updater = AppUpdater(this, updateChannel)
        updateChannel.setMethodCallHandler { call, result ->
            updater!!.handle(call.method, call.arguments as? Map<*, *> ?: emptyMap<Any, Any>(), result)
        }
        val status = RideStatusNotification(applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "thisstation/ride_status")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "update" -> {
                            status.update(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>())
                            result.success(null)
                        }
                        "stop" -> { status.stop(); result.success(null) }
                        "settings" -> {
                            startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("RIDE_STATUS_ERROR", "탑승 상태 알림을 표시하지 못했습니다.", null)
                }
            }
    }
}
