package dev.recepteksi.screen_rest

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.PowerManager

/**
 * The alarm at the end of a rest. The CPU is held awake while the app's launches run: they are
 * spread over some seconds, and with the screen off nothing else keeps the device awake.
 */
class WakeReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        val pending = goAsync()
        attempt("holding the CPU awake", Unit) {
            c.getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "screen_rest:alarm")
                .acquire(HOLD_MS)
        }
        RestController.wake(c)
        Handler(Looper.getMainLooper()).postDelayed({ pending?.finish() }, FINISH_MS)
    }

    private companion object {
        const val HOLD_MS = 15_000L
        /** A background broadcast may run this long; the wake lock carries on after it. */
        const val FINISH_MS = 9_000L
    }
}

/** Sets the wake again after a restart of the device. */
class RestoreReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action in ACTIONS) RestController.restore(c)
    }

    private companion object {
        val ACTIONS = setOf(Intent.ACTION_BOOT_COMPLETED, "android.intent.action.QUICKBOOT_POWERON")
    }
}
