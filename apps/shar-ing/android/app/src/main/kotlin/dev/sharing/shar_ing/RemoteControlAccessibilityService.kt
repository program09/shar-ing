package dev.sharing.shar_ing

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.Context
import android.graphics.Path
import android.graphics.PixelFormat
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent

/**
 * AccessibilityService that dispatches remote taps, swipes, system navigation,
 * and physical screen backlight dimming during an authenticated TLS mirror session.
 */
class RemoteControlAccessibilityService : AccessibilityService() {
    private var dimmerView: View? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // Not inspecting screen content; only dispatching user-authorized remote gestures.
    }

    override fun onInterrupt() {
        // No ongoing speech/feedback to interrupt.
    }

    override fun onDestroy() {
        setScreenDim(false)
        if (instance === this) {
            instance = null
        }
        super.onDestroy()
    }

    /**
     * Lowers the physical phone backlight to minimum (~0.5%) using a 1x1 transparent
     * accessibility overlay without affecting MediaProjection brightness on the Mac.
     */
    fun setScreenDim(enabled: Boolean): Boolean {
        mainHandler.post {
            val wm = getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return@post
            if (enabled) {
                if (dimmerView != null) return@post
                try {
                    val view = View(this)
                    val params = WindowManager.LayoutParams(
                        1,
                        1,
                        WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                            WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                        PixelFormat.TRANSLUCENT
                    ).apply {
                        gravity = Gravity.TOP or Gravity.START
                        screenBrightness = 0.005f
                    }
                    wm.addView(view, params)
                    dimmerView = view
                } catch (_: Exception) {
                }
            } else {
                dimmerView?.let { v ->
                    try {
                        wm.removeView(v)
                    } catch (_: Exception) {
                    }
                }
                dimmerView = null
            }
        }
        return true
    }

    fun performTap(xNorm: Float, yNorm: Float): Boolean {
        val dm = resources.displayMetrics
        val x = (xNorm.coerceIn(0f, 1f) * dm.widthPixels).coerceIn(1f, (dm.widthPixels - 1).toFloat())
        val y = (yNorm.coerceIn(0f, 1f) * dm.heightPixels).coerceIn(1f, (dm.heightPixels - 1).toFloat())

        val path = Path().apply { moveTo(x, y) }
        val stroke = GestureDescription.StrokeDescription(path, 0L, 45L)
        val gesture = GestureDescription.Builder().addStroke(stroke).build()
        return dispatchGesture(gesture, null, null)
    }

    fun performSwipe(
        startX: Float,
        startY: Float,
        endX: Float,
        endY: Float,
        durationMs: Long
    ): Boolean {
        val dm = resources.displayMetrics
        val sx = (startX.coerceIn(0f, 1f) * dm.widthPixels).coerceIn(1f, (dm.widthPixels - 1).toFloat())
        val sy = (startY.coerceIn(0f, 1f) * dm.heightPixels).coerceIn(1f, (dm.heightPixels - 1).toFloat())
        val ex = (endX.coerceIn(0f, 1f) * dm.widthPixels).coerceIn(1f, (dm.widthPixels - 1).toFloat())
        val ey = (endY.coerceIn(0f, 1f) * dm.heightPixels).coerceIn(1f, (dm.heightPixels - 1).toFloat())

        val path = Path().apply {
            moveTo(sx, sy)
            lineTo(ex, ey)
        }
        val safeDuration = durationMs.coerceIn(60L, 1200L)
        val stroke = GestureDescription.StrokeDescription(path, 0L, safeDuration)
        val gesture = GestureDescription.Builder().addStroke(stroke).build()
        return dispatchGesture(gesture, null, null)
    }

    fun performSystemAction(kind: String): Boolean {
        return when (kind) {
            "back" -> performGlobalAction(GLOBAL_ACTION_BACK)
            "home" -> performGlobalAction(GLOBAL_ACTION_HOME)
            "recents" -> performGlobalAction(GLOBAL_ACTION_RECENTS)
            "notifications" -> performGlobalAction(GLOBAL_ACTION_NOTIFICATIONS)
            "lock" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                performGlobalAction(GLOBAL_ACTION_LOCK_SCREEN)
            } else {
                false
            }
            else -> false
        }
    }

    companion object {
        @Volatile
        var instance: RemoteControlAccessibilityService? = null
            private set
    }
}
