package com.example.al_sheikha_admin

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    createAlshaikhaNotificationChannel()
    super.onCreate(savedInstanceState)
  }

  private fun createAlshaikhaNotificationChannel() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      val manager = getSystemService(NotificationManager::class.java)
      if (manager.getNotificationChannel("alshaikha_alerts_v2") == null) {
        val channel = NotificationChannel(
          "alshaikha_alerts_v2",
          "إشعارات الشيخة",
          NotificationManager.IMPORTANCE_HIGH
        ).apply {
          description = "رسائل العملاء والحجوزات والتحديثات"
          enableVibration(true)
          setShowBadge(true)
        }
        manager.createNotificationChannel(channel)
      }
    }
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    SharedStoreChannel(this).attach(flutterEngine)
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "al_sheikha/apk_info")
      .setMethodCallHandler { call, result ->
        if (call.method != "getApkInfo") {
          result.notImplemented()
        } else {
          val path = call.argument<String>("path")
          if (path.isNullOrBlank()) {
            result.error("INVALID_PATH", "APK path is missing", null)
          } else {
            try {
              val info = packageManager.getPackageArchiveInfo(path, 0)
              if (info == null) {
                result.error("INVALID_APK", "Unable to read APK package information", null)
              } else {
                @Suppress("DEPRECATION")
                val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                  info.longVersionCode
                } else {
                  @Suppress("DEPRECATION")
                  info.versionCode.toLong()
                }
                result.success(mapOf(
                  "packageName" to info.packageName,
                  "versionName" to (info.versionName ?: ""),
                  "versionCode" to versionCode.toString()
                ))
              }
            } catch (error: Exception) {
              result.error("APK_INFO_ERROR", error.message, null)
            }
          }
        }
      }
  }
}
