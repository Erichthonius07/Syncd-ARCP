package com.example.frontend_sync_d

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Context
import android.graphics.Path
import android.graphics.Point
import android.hardware.display.DisplayManager
import android.util.Log
import android.view.Display
import android.view.accessibility.AccessibilityEvent

/**
 * Injects guests' taps/swipes into whatever app is on the host's screen.
 *
 * Android creates this service itself when the user enables it in
 * Settings > Accessibility. MainActivity reaches it through [instance]
 * (previously nothing ever assigned it, so every tap was silently dropped).
 */
class AccessibilityTapService : AccessibilityService() {

    companion object {
        private const val TAG = "SyncdTap"

        @Volatile
        var instance: AccessibilityTapService? = null
            private set
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        Log.i(TAG, "Accessibility service connected")
    }

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        instance = null
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        instance = null
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}

    override fun onInterrupt() {}

    /**
     * Real screen size in pixels (status/nav bars included), in the CURRENT
     * orientation. This matches both the MediaProjection frame the guests see
     * and the coordinate space of dispatchGesture().
     */
    private fun screenSize(): Point {
        val dm = getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
        val p = Point()
        @Suppress("DEPRECATION")
        dm.getDisplay(Display.DEFAULT_DISPLAY).getRealSize(p)
        return p
    }

    /**
     * Gesture from normalized (0..1) host-screen coordinates. A tap is a
     * gesture whose start == end.
     */
    fun injectNormalized(x1: Double, y1: Double, x2: Double, y2: Double, durationMs: Long): Boolean {
        val size = screenSize()
        fun px(v: Double, max: Int) = (v.coerceIn(0.0, 1.0) * (max - 1)).toFloat()
        return dispatchStroke(
            px(x1, size.x), px(y1, size.y),
            px(x2, size.x), px(y2, size.y),
            durationMs
        )
    }

    private fun dispatchStroke(x1: Float, y1: Float, x2: Float, y2: Float, durationMs: Long): Boolean {
        val path = Path().apply {
            moveTo(x1, y1)
            // A zero-length path is rejected; nudge taps by one pixel.
            if (x1 == x2 && y1 == y2) lineTo(x2 + 1f, y2 + 1f) else lineTo(x2, y2)
        }
        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0, durationMs.coerceIn(1L, 5000L)))
            .build()
        return dispatchGesture(gesture, null, null)
    }

    // --- pixel-based helpers kept from the original version ---
    fun performTap(x: Float, y: Float) = dispatchStroke(x, y, x, y, 100)

    fun performSwipe(startX: Float, startY: Float, endX: Float, endY: Float, duration: Long) =
        dispatchStroke(startX, startY, endX, endY, duration)
}
