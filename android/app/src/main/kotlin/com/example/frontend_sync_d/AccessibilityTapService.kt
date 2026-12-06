package com.example.frontend_sync_d

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.annotation.SuppressLint
import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Point
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Display
import android.view.Gravity
import android.view.View
import android.view.WindowManager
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
        mainHandler.removeCallbacksAndMessages(null)
        removeBlockers()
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

    // ---------------------------------------------------------------------
    // Simultaneous input from several guests.
    //
    // Android runs ONE injected gesture at a time: dispatching a new one
    // cancels the one in progress. So instead of dispatching every tap
    // immediately, strokes that arrive close together are batched into a
    // single multi-finger gesture, and the next batch waits until the
    // current gesture has finished. Nobody's tap gets cancelled.
    // ---------------------------------------------------------------------
    private class Stroke(val x1: Float, val y1: Float, val x2: Float, val y2: Float, val durationMs: Long)

    private val mainHandler = Handler(Looper.getMainLooper())
    private val pending = ArrayDeque<Stroke>()
    private var gestureInFlight = false
    private var flushScheduled = false
    private val batchWindowMs = 8L

    /**
     * Gesture from normalized (0..1) host-screen coordinates. A tap is a
     * gesture whose start == end. Queued; returns true once accepted.
     */
    fun injectNormalized(x1: Double, y1: Double, x2: Double, y2: Double, durationMs: Long): Boolean {
        val size = screenSize()
        fun px(v: Double, max: Int) = (v.coerceIn(0.0, 1.0) * (max - 1)).toFloat()
        enqueue(Stroke(px(x1, size.x), px(y1, size.y), px(x2, size.x), px(y2, size.y), durationMs))
        return true
    }

    private fun enqueue(stroke: Stroke) {
        mainHandler.post {
            if (pending.size >= 32) pending.removeFirst() // never build an endless backlog
            pending.addLast(stroke)
            scheduleFlush()
        }
    }

    private fun scheduleFlush() {
        if (flushScheduled || gestureInFlight) return
        flushScheduled = true
        mainHandler.postDelayed({
            flushScheduled = false
            flush()
        }, batchWindowMs)
    }

    private fun flush() {
        if (gestureInFlight || pending.isEmpty()) return
        val max = GestureDescription.getMaxStrokeCount().coerceAtMost(10)
        val builder = GestureDescription.Builder()
        var count = 0
        while (count < max && pending.isNotEmpty()) {
            val s = pending.removeFirst()
            val path = Path().apply {
                moveTo(s.x1, s.y1)
                // A zero-length path is rejected; nudge taps by one pixel.
                if (s.x1 == s.x2 && s.y1 == s.y2) lineTo(s.x2 + 1f, s.y2 + 1f) else lineTo(s.x2, s.y2)
            }
            builder.addStroke(GestureDescription.StrokeDescription(path, 0, s.durationMs.coerceIn(1L, 5000L)))
            count++
        }
        gestureInFlight = true
        val gesture = builder.build()
        // Our own blockers would swallow the injected touch too: let touches
        // through first, and give the system a moment to apply that.
        if (setBlockersTouchable(false)) {
            mainHandler.postDelayed({ dispatch(gesture, count) }, blockerSwitchMs)
        } else {
            dispatch(gesture, count)
        }
    }

    private fun dispatch(gesture: GestureDescription, count: Int) {
        val accepted = dispatchGesture(gesture, object : GestureResultCallback() {
            override fun onCompleted(gestureDescription: GestureDescription?) = next()
            override fun onCancelled(gestureDescription: GestureDescription?) = next()
        }, mainHandler)
        if (!accepted) {
            Log.w(TAG, "dispatchGesture rejected ($count strokes)")
            next()
        }
    }

    private fun next() {
        gestureInFlight = false
        if (pending.isNotEmpty()) {
            scheduleFlush()
        } else {
            mainHandler.removeCallbacks(restoreBlockers)
            mainHandler.postDelayed(restoreBlockers, blockerRestoreMs)
        }
    }

    // ---------------------------------------------------------------------
    // Blocking guests' areas on the host's own screen.
    //
    // While a game is streamed, invisible overlays sit on top of every
    // guest's region so the host's fingers can't press other players'
    // buttons. They're transparent, so they don't show up in the stream.
    // They let touches through briefly while a guest's gesture is injected.
    // ---------------------------------------------------------------------
    private val blockers = mutableListOf<View>()
    private var blockedRegions: List<DoubleArray> = emptyList()
    private var blockersTouchable = true
    private val blockerSwitchMs = 32L
    private val blockerRestoreMs = 400L
    private val restoreBlockers = Runnable {
        if (!gestureInFlight && pending.isEmpty()) setBlockersTouchable(true)
    }

    /** Regions as normalized [left, top, right, bottom]; empty list removes all. */
    fun setBlockedRegions(regions: List<DoubleArray>) {
        mainHandler.post {
            blockedRegions = regions
            showBlockers()
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // Pixel positions change when the host rotates.
        if (blockedRegions.isNotEmpty()) mainHandler.post { showBlockers() }
    }

    private fun windowManager() = getSystemService(Context.WINDOW_SERVICE) as WindowManager

    private fun blockerFlags(touchable: Boolean): Int {
        var f = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
        if (!touchable) f = f or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        return f
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun showBlockers() {
        removeBlockers()
        if (blockedRegions.isEmpty()) return
        val size = screenSize()
        val wm = windowManager()
        for (r in blockedRegions) {
            val left = (r[0].coerceIn(0.0, 1.0) * size.x).toInt()
            val top = (r[1].coerceIn(0.0, 1.0) * size.y).toInt()
            val right = (r[2].coerceIn(0.0, 1.0) * size.x).toInt()
            val bottom = (r[3].coerceIn(0.0, 1.0) * size.y).toInt()
            if (right <= left || bottom <= top) continue
            val lp = WindowManager.LayoutParams(
                right - left,
                bottom - top,
                WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                blockerFlags(blockersTouchable),
                PixelFormat.TRANSLUCENT,
            ).apply {
                gravity = Gravity.TOP or Gravity.START
                x = left
                y = top
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    layoutInDisplayCutoutMode =
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    setFitInsetsTypes(0)
                    layoutInDisplayCutoutMode =
                        WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                }
            }
            val view = View(this).apply {
                setBackgroundColor(Color.TRANSPARENT)
                setOnTouchListener { _, _ -> true } // swallow the host's touch
            }
            try {
                wm.addView(view, lp)
                blockers.add(view)
            } catch (e: Exception) {
                Log.w(TAG, "Could not add blocker", e)
            }
        }
        Log.i(TAG, "Blocking ${blockers.size} guest region(s)")
    }

    private fun removeBlockers() {
        val wm = windowManager()
        for (v in blockers) {
            try {
                wm.removeView(v)
            } catch (_: Exception) {
            }
        }
        blockers.clear()
    }

    /** Returns true if the state actually changed (and blockers exist). */
    private fun setBlockersTouchable(touchable: Boolean): Boolean {
        if (blockersTouchable == touchable) return false
        blockersTouchable = touchable
        if (blockers.isEmpty()) return false
        val wm = windowManager()
        for (v in blockers) {
            val lp = v.layoutParams as? WindowManager.LayoutParams ?: continue
            lp.flags = blockerFlags(touchable)
            try {
                wm.updateViewLayout(v, lp)
            } catch (_: Exception) {
            }
        }
        return true
    }

    // --- pixel-based helpers kept from the original version ---
    fun performTap(x: Float, y: Float): Boolean {
        enqueue(Stroke(x, y, x, y, 60))
        return true
    }

    fun performSwipe(startX: Float, startY: Float, endX: Float, endY: Float, duration: Long): Boolean {
        enqueue(Stroke(startX, startY, endX, endY, duration))
        return true
    }
}
