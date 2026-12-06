package com.example.frontend_sync_d

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import android.text.TextUtils
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val channelName = "com.syncd/accessibility"
    private var channel: MethodChannel? = null

    // Payload of the notification that opened the app, read once by Flutter.
    private var launchPayload: String? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        launchPayload = intent?.getStringExtra(NotificationHelper.EXTRA_PAYLOAD)
        super.onCreate(savedInstanceState)
    }

    // App already open: a tapped notification arrives here.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val payload = intent.getStringExtra(NotificationHelper.EXTRA_PAYLOAD) ?: return
        channel?.invokeMethod("notificationTapped", payload)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel = methodChannel
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                // Normalized (0..1) coordinates from a guest -> real pixels on this screen.
                "injectGesture" -> {
                    val service = AccessibilityTapService.instance
                    if (service == null) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val x1 = call.argument<Number>("x1")?.toDouble()
                    val y1 = call.argument<Number>("y1")?.toDouble()
                    if (x1 == null || y1 == null) {
                        result.error("BAD_ARGS", "x1/y1 required", null)
                        return@setMethodCallHandler
                    }
                    val x2 = call.argument<Number>("x2")?.toDouble() ?: x1
                    val y2 = call.argument<Number>("y2")?.toDouble() ?: y1
                    val duration = call.argument<Number>("durationMs")?.toLong() ?: 60L
                    result.success(service.injectNormalized(x1, y1, x2, y2, duration))
                }
                // Host only: invisible touch blockers over the guests' regions.
                // regions = list of [left, top, right, bottom] (0..1); [] = none.
                "setBlockedRegions" -> {
                    val service = AccessibilityTapService.instance
                    if (service == null) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val raw = call.argument<List<List<Number>>>("regions") ?: emptyList()
                    val regions = raw.filter { it.size == 4 }
                        .map { r -> DoubleArray(4) { i -> r[i].toDouble() } }
                    service.setBlockedRegions(regions)
                    result.success(true)
                }
                "performTap" -> {
                    val x = call.argument<Number>("x")?.toFloat()
                    val y = call.argument<Number>("y")?.toFloat()
                    if (x == null || y == null) {
                        result.error("BAD_ARGS", "x/y required", null)
                    } else {
                        result.success(AccessibilityTapService.instance?.performTap(x, y) ?: false)
                    }
                }
                "startCaptureService" -> {
                    requestNotificationPermissionIfNeeded()
                    ScreenCaptureService.start(this)
                    result.success(null)
                }
                "stopCaptureService" -> {
                    ScreenCaptureService.stop(this)
                    result.success(null)
                }
                // Kept for old callers: capture permission is now requested by
                // flutter_webrtc (Helper.requestCapturePermission).
                "startScreenCapture" -> result.success(null)
                "requestAccessibilityPermission" -> {
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    result.success(null)
                }
                "isAccessibilityServiceEnabled" -> result.success(isAccessibilityServiceEnabled())
                // Game library: installed launchable apps (games first) and launching one.
                "listApps" -> {
                    val appContext = applicationContext
                    Thread {
                        val apps = try {
                            AppScanner.scan(appContext)
                        } catch (e: Exception) {
                            null
                        }
                        runOnUiThread {
                            if (apps == null) result.error("SCAN_FAILED", "Could not list apps", null)
                            else result.success(apps)
                        }
                    }.start()
                }
                "launchApp" -> {
                    val pkg = call.argument<String>("packageName")
                    result.success(pkg != null && AppScanner.launch(this, pkg))
                }
                // Phone notifications (invites, messages, friend requests).
                "showNotification" -> {
                    val id = call.argument<Number>("id")?.toInt() ?: 0
                    val title = call.argument<String>("title") ?: "Sync'd"
                    val body = call.argument<String>("body") ?: ""
                    result.success(NotificationHelper.show(this, id, title, body, call.argument<String>("payload")))
                }
                "notificationsEnabled" -> result.success(NotificationHelper.canNotify(this))
                "requestNotificationPermission" -> {
                    requestNotificationPermissionIfNeeded()
                    result.success(null)
                }
                "getLaunchPayload" -> {
                    result.success(launchPayload)
                    launchPayload = null
                }
                "isAppInstalled" -> {
                    val pkg = call.argument<String>("packageName")
                    result.success(pkg != null && AppScanner.isInstalled(this, pkg))
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Reads the system list of enabled services (getRunningServices no longer works). */
    private fun isAccessibilityServiceEnabled(): Boolean {
        if (AccessibilityTapService.instance != null) return true
        val expected = ComponentName(this, AccessibilityTapService::class.java)
        val enabled = Settings.Secure.getString(
            contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
        ) ?: return false
        val splitter = TextUtils.SimpleStringSplitter(':')
        splitter.setString(enabled)
        for (component in splitter) {
            if (ComponentName.unflattenFromString(component) == expected) return true
        }
        return false
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 77)
        }
    }
}
