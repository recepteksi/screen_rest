package dev.recepteksi.screen_rest

import android.content.Context
import android.content.Intent
import android.graphics.PixelFormat
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.WindowManager

/** Brings the app back to the front after a rest. */
internal object Launcher {
    /** On the launch intent of a wake. */
    const val EXTRA_WAKE = "dev.recepteksi.screen_rest.WAKE"

    /**
     * Some TVs bring their own launcher up a few seconds after the screen comes on and cover the
     * app, so the launch is repeated; while the app is in front a repeat does nothing.
     */
    private val DELAYS_MS = longArrayOf(300, 3000, 7000)
    private const val ANCHOR_MS = 1500L

    /** Android 10+ lets an app in the background open a screen only with this permission. */
    fun allowed(c: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || Settings.canDrawOverlays(c)

    fun intent(c: Context): Intent? =
        c.packageManager.run {
            getLaunchIntentForPackage(c.packageName)
                ?: getLeanbackLaunchIntentForPackage(c.packageName)
        }

    fun open(c: Context) {
        val i = intent(c)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
            ?.putExtra(EXTRA_WAKE, true) ?: return
        val main = Handler(Looper.getMainLooper())
        val anchor = addAnchor(c)
        for (delay in DELAYS_MS) {
            main.postDelayed({
                try {
                    c.startActivity(i)
                } catch (_: Exception) {
                    // Refused in the background: the permission is missing.
                }
            }, delay)
        }
        if (anchor != null) {
            main.postDelayed({
                try {
                    c.getSystemService(WindowManager::class.java).removeView(anchor)
                } catch (_: Exception) {}
            }, DELAYS_MS.last() + ANCHOR_MS)
        }
    }

    /** Android 15+ honours the permission only while the app has a window: one clear pixel. */
    private fun addAnchor(c: Context): View? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !Settings.canDrawOverlays(c)) return null
        return try {
            View(c).also {
                c.getSystemService(WindowManager::class.java).addView(
                    it,
                    WindowManager.LayoutParams(
                        1, 1,
                        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                            WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE,
                        PixelFormat.TRANSPARENT,
                    ).apply { gravity = Gravity.TOP or Gravity.START },
                )
            }
        } catch (_: Exception) {
            null
        }
    }
}
