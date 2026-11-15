package com.thisstation.this_station

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent
import android.provider.Settings

class MainActivity : FlutterActivity() {
    /** Back on the home screen keeps the app (and its state) in the background. */
    override fun popSystemNavigator(): Boolean {
        moveTaskToBack(true)
        return true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
