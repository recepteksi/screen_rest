package dev.recepteksi.screen_rest

import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.view.WindowManager

/**
 * The rest and its wake.
 *
 * The wake has three ways; the first one to come calls [wake] and cancels the others:
 *  1. an alarm clock (exact, the system leaves Doze for it) where exact alarms are allowed: always
 *     before Android 12, later when the app declares the permission;
 *  2. else an inexact alarm of [WINDOW_MS] and one that may also fire in Doze;
 *  3. a timer in this process, the CPU held awake for the length of the rest, for firmware that
 *     delays or drops alarms. The screen, most of the power, is off all the same.
 *
 * [awake] undoes the dark picture at once but keeps the wake: a screen switched on at night and
 * off again by hand still wakes. [wake] leaves alone a device that is in use by then.
 */
internal object RestController {
    private const val PREFS = "screen_rest"
    private const val KEY_WAKE_AT = "wakeAt"
    private const val KEY_RESTING = "resting"
    private const val REQUEST = 7301
    private const val IDLE_REQUEST = 7302
    private const val SHOW_REQUEST = 7303
    /** The shortest window Android allows an inexact alarm. */
    private const val WINDOW_MS = 10 * 60_000L
    /** The timer comes this long after the alarm, which has the system's help. */
    private const val TIMER_AFTER_MS = 5_000L
    private const val LIGHT_FOR_MS = 15_000L
    /** After a wake the window stops asking to switch the screen on by itself. */
    private const val TURN_ON_FOR_MS = 60_000L
    private val RETRIES_MS = longArrayOf(3_000L, 6_000L)

    private val main = Handler(Looper.getMainLooper())
    private var pendingOff: Runnable? = null
    private var timer: Runnable? = null
    private var cpu: PowerManager.WakeLock? = null
    private var heldScreen = false
    /** The rest itself holds the screen on, dark ([Screensaver]). */
    private var holds = false
    /** The picture was darkened and not brought back yet. */
    private var dark = false

    /** Told `woke` or `interrupted` while the Flutter side is there. */
    var onEvent: ((String) -> Unit)? = null

    fun resting(c: Context): Boolean = prefs(c).getBoolean(KEY_RESTING, false)

    fun rest(a: Activity, ms: Long, offAfterMs: Long, inFront: () -> Boolean) {
        val app = a.applicationContext
        val at = System.currentTimeMillis() + ms
        val keepOn = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (!resting(app)) heldScreen = a.window.attributes.flags and keepOn != 0
        // A screen that cannot be switched off must not show a screensaver instead.
        holds = !ScreenOffAdmin.active(app) && Screensaver.starts(app)
        if (holds) a.window.addFlags(keepOn) else a.window.clearFlags(keepOn)
        brightness(a, WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_OFF)
        dark = true
        prefs(app).edit().putBoolean(KEY_RESTING, true).putLong(KEY_WAKE_AT, at).apply()
        schedule(app, at)
        startTimer(app, ms + TIMER_AFTER_MS)
        // Switching the screen off can bring up a lock screen that a remote cannot swipe away.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) a.setShowWhenLocked(true)
        cancelOff()
        val off = Runnable {
            pendingOff = null
            if (inFront()) ScreenOffAdmin.screenOff(app) else left(a)
        }
        pendingOff = off
        main.postDelayed(off, offAfterMs)
    }

    fun exact(c: Context): Boolean = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
        c.getSystemService(AlarmManager::class.java)?.canScheduleExactAlarms() == true

    // Checked by [exact]; the permission is the app's to declare.
    @SuppressLint("MissingPermission")
    private fun schedule(c: Context, at: Long) {
        val am = c.getSystemService(AlarmManager::class.java) ?: return
        cancelAlarms(c)
        try {
            if (exact(c)) {
                val show = Launcher.intent(c)?.let {
                    PendingIntent.getActivity(
                        c, SHOW_REQUEST, it,
                        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                    )
                }
                am.setAlarmClock(AlarmManager.AlarmClockInfo(at, show), alarm(c, REQUEST))
                return
            }
        } catch (_: Exception) {
            // Refused after all: the inexact ones below.
        }
        try {
            am.setWindow(AlarmManager.RTC_WAKEUP, at, WINDOW_MS, alarm(c, REQUEST))
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm(c, IDLE_REQUEST))
        } catch (_: Exception) {
            // The timer is left.
        }
    }

    private fun startTimer(c: Context, wait: Long) {
        stopTimer()
        try {
            cpu = c.getSystemService(PowerManager::class.java)
                ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "screen_rest:rest")
                ?.apply {
                    setReferenceCounted(false)
                    acquire(wait + LIGHT_FOR_MS)
                }
        } catch (_: Exception) {}
        timer = Runnable { wake(c) }.also { main.postDelayed(it, wait) }
    }

    private fun stopTimer() {
        timer?.let { main.removeCallbacks(it) }
        timer = null
        try {
            cpu?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {}
        cpu = null
    }

    /** The rest is over: screen on, app in front. Called by an alarm or the timer. */
    fun wake(c: Context) {
        val app = c.applicationContext
        // The second alarm of a pair, or one that was already cancelled.
        if (!prefs(app).contains(KEY_WAKE_AT)) return
        val was = resting(app)
        forget(app)
        cancelOff()
        val pm = app.getSystemService(PowerManager::class.java)
        if (pm?.isInteractive == true && !was) return
        light(app)
        for (delay in RETRIES_MS) {
            main.postDelayed({ if (pm?.isInteractive == false) light(app) }, delay)
        }
        Launcher.open(app)
        onEvent?.invoke("woke")
    }

    /** The device restarted during a rest: its alarm is gone, the time is not. */
    fun restore(c: Context) {
        val at = prefs(c).getLong(KEY_WAKE_AT, 0L)
        if (at > System.currentTimeMillis()) schedule(c.applicationContext, at) else forget(c)
    }

    fun cancel(c: Context, a: Activity?) {
        val was = resting(c)
        forget(c)
        cancelOff()
        if ((was || dark) && a != null) bright(a)
    }

    private fun forget(c: Context) {
        stopTimer()
        prefs(c).edit().remove(KEY_WAKE_AT).remove(KEY_RESTING).apply()
        cancelAlarms(c)
    }

    private fun cancelAlarms(c: Context) {
        c.getSystemService(AlarmManager::class.java)?.run {
            cancel(alarm(c, REQUEST))
            cancel(alarm(c, IDLE_REQUEST))
        }
    }

    private fun cancelOff() {
        pendingOff?.let { main.removeCallbacks(it) }
        pendingOff = null
    }

    /** Somebody is there: the picture comes back, the wake stays set. */
    fun awake(a: Activity) {
        cancelOff()
        val was = resting(a)
        prefs(a).edit().putBoolean(KEY_RESTING, false).apply()
        if (was || dark) bright(a)
        if (!was) return
        onEvent?.invoke("interrupted")
    }

    /** The app is in front again after [wake] or [awake]. */
    fun bright(a: Activity) {
        brightness(a, WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE)
        val keepOn = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (heldScreen) a.window.addFlags(keepOn) else if (holds) a.window.clearFlags(keepOn)
        heldScreen = false
        holds = false
        dark = false
        dismissKeyguard(a)
    }

    /**
     * The app is seen again. Also after a wake whose launch the system refused (the permission is
     * missing): the screen came on over an app that was still dark.
     */
    fun seen(a: Activity) {
        if (resting(a)) awake(a) else if (dark) bright(a)
    }

    /** Another app came to the front while the screen is on: this device is in use. */
    fun left(a: Activity) {
        if (a.getSystemService(PowerManager::class.java)?.isInteractive == true) awake(a)
    }

    /** For the launch intent of a wake. */
    fun turnScreenOnFor(a: Activity, intent: Intent?) {
        if (intent?.getBooleanExtra(Launcher.EXTRA_WAKE, false) != true) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            a.setTurnScreenOn(true)
            a.setShowWhenLocked(true)
            main.postDelayed({ a.setTurnScreenOn(false) }, TURN_ON_FOR_MS)
        }
        bright(a)
    }

    /** A lock screen without a PIN goes away by itself; one with a PIN is left alone. */
    private fun dismissKeyguard(a: Activity) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            val km = a.getSystemService(KeyguardManager::class.java) ?: return
            if (km.isKeyguardLocked && !km.isDeviceSecure) km.requestDismissKeyguard(a, null)
        } catch (_: Exception) {}
    }

    private fun brightness(a: Activity, value: Float) {
        a.window.attributes = a.window.attributes.apply { screenBrightness = value }
    }

    @Suppress("DEPRECATION")
    private fun light(c: Context) {
        try {
            c.getSystemService(PowerManager::class.java)
                ?.newWakeLock(
                    PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or
                        PowerManager.ON_AFTER_RELEASE,
                    "screen_rest:wake",
                )
                ?.acquire(LIGHT_FOR_MS)
        } catch (_: Exception) {
            // A firmware that refuses: the app still opens when the screen is switched on.
        }
    }

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun alarm(c: Context, request: Int): PendingIntent = PendingIntent.getBroadcast(
        c, request, Intent(c, WakeReceiver::class.java),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )
}
