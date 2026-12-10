package com.billfern.app

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The approved device channel (Phase 7, decision D6): the IANA
        // time-zone id and opening notification settings, plus the app
        // version (Phase 8). It takes no arguments and returns nothing else.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.arguments != null) {
                    result.error("invalid_arguments", null, null)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "timeZoneId" -> result.success(TimeZone.getDefault().id)
                    "openNotificationSettings" ->
                        result.success(openNotificationSettings())
                    "appVersion" -> result.success(appVersion())
                    else -> result.notImplemented()
                }
            }
    }

    /** Billfern's notification settings, or its app details before API 26. */
    private fun openNotificationSettings(): Boolean {
        val intent =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                    .setData(Uri.fromParts("package", packageName, null))
            }
        return try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    /** The version name and code (Phase 8, Settings); empty if unknown. */
    @Suppress("DEPRECATION")
    private fun appVersion(): Map<String, String> =
        try {
            val info = packageManager.getPackageInfo(packageName, 0)
            val code =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    info.longVersionCode.toString()
                } else {
                    info.versionCode.toString()
                }
            mapOf("version" to (info.versionName ?: ""), "build" to code)
        } catch (e: Exception) {
            mapOf("version" to "", "build" to "")
        }

    private companion object {
        const val DEVICE_CHANNEL = "com.billfern.app/device"
    }
}
