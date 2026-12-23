package dev.recepteksi.screen_rest

import org.mockito.ArgumentMatchers.eq
import org.mockito.ArgumentMatchers.anyLong
import org.mockito.ArgumentMatchers.any
import android.content.ContextWrapper
import org.mockito.Mockito.`when`
import org.mockito.Mockito.verify
import org.mockito.Mockito.times
import org.mockito.Mockito.mock
import android.content.Context
import android.app.Activity
import android.app.AlarmManager
import android.app.Application
import android.app.KeyguardManager
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowAlarmManager
import org.robolectric.shadows.ShadowLooper
import org.robolectric.shadows.ShadowPowerManager
import java.util.concurrent.TimeUnit

/** Android 7 (oldest supported), 9, 11, 14 and 15, on the computer. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 26, 27, 28, 29, 30, 31, 33, 34, 35, 36], application = Application::class)
class RestControllerTest {
    private val app: Application get() = RuntimeEnvironment.getApplication()
    private val alarms get() = shadowOf(app.getSystemService(AlarmManager::class.java))
    private val power get() = app.getSystemService(PowerManager::class.java)
    private val admin get() = ComponentName(app, ScreenOffAdmin::class.java)
    private val hour = 3_600_000L
    private val events = mutableListOf<String>()
    private lateinit var board: Activity
    private var inFront = true

    @Before
    fun aBoard() {
        shadowOf(app.packageManager).setSystemFeature(PackageManager.FEATURE_DEVICE_ADMIN, true)
        shadowOf(app.getSystemService(DevicePolicyManager::class.java)).setActiveAdmin(admin)
        ShadowAlarmManager.setCanScheduleExactAlarms(true)
        ShadowPowerManager.clearWakeLocks()
        screen(true)
        board = Robolectric.buildActivity(Activity::class.java).setup().get()
        board.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        RestController.onEvent = { events += it }
    }

    @After
    fun nothingLeftOver() = RestController.cancel(app, board)

    private fun screen(on: Boolean) = shadowOf(power).turnScreenOn(on)

    private fun pass(ms: Long) = ShadowLooper.idleMainLooper(ms, TimeUnit.MILLISECONDS)

    private fun rest() = RestController.rest(board, hour, 8_000) { inFront }

    private fun switchedOff() = app.getSystemService(KeyguardManager::class.java).isKeyguardLocked

    private fun keepsOn() =
        board.window.attributes.flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON != 0

    private fun opened(): Intent? {
        pass(500)
        return shadowOf(app).nextStartedActivity
    }

    @Test
    fun `a rest darkens the picture, then switches the screen off`() {
        rest()
        assertEquals(0f, board.window.attributes.screenBrightness)
        assertFalse(keepsOn())
        assertFalse(switchedOff())
        pass(9_000)
        assertTrue(switchedOff())
    }

    @Test
    fun `without the power to lock the picture is dark and nothing breaks`() {
        app.getSystemService(DevicePolicyManager::class.java).removeActiveAdmin(admin)
        rest()
        pass(9_000)
        assertFalse(switchedOff())
        assertEquals(0f, board.window.attributes.screenBrightness)
    }

    private fun screensaver(on: Boolean) {
        val value = if (on) 1 else 0
        Settings.Secure.putInt(app.contentResolver, "screensaver_enabled", value)
        Settings.Secure.putInt(app.contentResolver, "screensaver_activate_on_sleep", value)
    }

    // Seen on an Android 16 TV, 2026-12-23: its photos came over the dark picture and ended the rest.
    @Test
    fun `where the screen cannot be switched off no screensaver lights it up`() {
        app.getSystemService(DevicePolicyManager::class.java).removeActiveAdmin(admin)
        screensaver(true)
        rest()
        assertTrue("held on, so no screensaver starts", keepsOn())
        assertEquals(0f, board.window.attributes.screenBrightness)
    }

    @Test
    fun `a screen the rest held on is let go after it`() {
        app.getSystemService(DevicePolicyManager::class.java).removeActiveAdmin(admin)
        board.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        screensaver(true)
        rest()
        assertTrue(keepsOn())
        RestController.awake(board)
        assertFalse("as it was before the rest", keepsOn())
    }

    @Test
    fun `without a screensaver the TV may go to sleep by itself`() {
        app.getSystemService(DevicePolicyManager::class.java).removeActiveAdmin(admin)
        screensaver(false)
        rest()
        assertFalse(keepsOn())
    }

    @Test
    fun `a screensaver does not matter where the screen is switched off`() {
        screensaver(true)
        rest()
        assertFalse(keepsOn())
        pass(9_000)
        assertTrue(switchedOff())
    }

    @Test
    fun `the wake is an exact alarm clock at the end of the rest`() {
        val end = System.currentTimeMillis() + hour
        rest()
        val alarm = alarms.scheduledAlarms.single()
        assertNotNull(alarm.alarmClockInfo)
        assertEquals(end.toDouble(), alarm.triggerAtMs.toDouble(), 2_000.0)
    }

    @Test
    @Config(sdk = [34])
    fun `without exact alarms there are two inexact ones, one for Doze`() {
        ShadowAlarmManager.setCanScheduleExactAlarms(false)
        rest()
        assertEquals(2, alarms.scheduledAlarms.size)
        assertEquals(1, alarms.scheduledAlarms.count { it.isAllowWhileIdle })
    }

    @Test
    fun `the wake lights the screen and opens the app once`() {
        rest()
        pass(9_000)
        screen(false)
        ShadowPowerManager.clearWakeLocks()
        RestController.wake(app)
        assertTrue(ShadowPowerManager.getLatestWakeLock().isHeld)
        assertTrue(opened()!!.getBooleanExtra(Launcher.EXTRA_WAKE, false))
        assertTrue(alarms.scheduledAlarms.isEmpty())
        RestController.wake(app)
        assertEquals(listOf("woke"), events)
    }

    @Test
    fun `a device that drops the alarm wakes by the timer`() {
        rest()
        pass(9_000)
        screen(false)
        pass(hour - 60_000)
        assertNull(shadowOf(app).nextStartedActivity)
        pass(60_000)
        assertNotNull(opened())
    }

    @Test
    fun `somebody there brings the picture back and is left alone at the end`() {
        rest()
        RestController.awake(board)
        assertEquals(-1f, board.window.attributes.screenBrightness)
        assertTrue("held on again as before", keepsOn())
        pass(9_000)
        assertFalse(switchedOff())
        RestController.wake(app)
        assertNull(opened())
        assertEquals(listOf("interrupted"), events)
    }

    @Test
    fun `switched on and off again by hand it still wakes`() {
        rest()
        RestController.awake(board)
        screen(false)
        RestController.wake(app)
        assertNotNull(opened())
    }

    @Test
    fun `leaving the app before the screen goes off keeps it on`() {
        rest()
        inFront = false
        pass(9_000)
        assertFalse(switchedOff())
        RestController.wake(app)
        assertNull(opened())
    }

    @Test
    fun `a wake whose launch was refused does not leave the picture dark`() {
        rest()
        pass(9_000)
        screen(false)
        RestController.wake(app)
        RestController.seen(board) // the screen came on over the app, no new intent
        assertEquals(-1f, board.window.attributes.screenBrightness)
        assertTrue(keepsOn())
        assertEquals(listOf("woke"), events)
    }

    @Test
    fun `the app's own admin receiver keeps the permission it was given`() {
        val own = ComponentName(app, "com.example.OldAdmin")
        shadowOf(app.packageManager).run {
            addReceiverIfNotPresent(own)
            addIntentFilterForReceiver(own, IntentFilter("android.app.action.DEVICE_ADMIN_ENABLED"))
        }
        shadowOf(app.getSystemService(DevicePolicyManager::class.java)).setActiveAdmin(own)
        assertTrue(ScreenOffAdmin.active(app))
        ScreenOffAdmin.release(app)
        assertFalse(app.getSystemService(DevicePolicyManager::class.java).isAdminActive(own))
    }

    @Test
    fun `a restart during the rest keeps the wake`() {
        rest()
        val at = alarms.scheduledAlarms.single().triggerAtMs
        alarms.nextScheduledAlarm
        assertTrue(alarms.scheduledAlarms.isEmpty())
        RestoreReceiver().onReceive(app, Intent(Intent.ACTION_BOOT_COMPLETED))
        assertEquals(at, alarms.scheduledAlarms.single().triggerAtMs)
    }

    @Test
    fun `a cancelled rest does not wake and gives the picture back`() {
        rest()
        RestController.cancel(app, board)
        assertTrue(keepsOn())
        assertTrue(alarms.scheduledAlarms.isEmpty())
        pass(2 * hour)
        assertNull(shadowOf(app).nextStartedActivity)
        assertTrue(events.isEmpty())
    }

    @Test
    fun `a second rest replaces the first`() {
        rest()
        RestController.rest(board, 2 * hour, 8_000) { inFront }
        assertEquals(1, alarms.scheduledAlarms.size)
        pass(hour + 60_000)
        assertTrue(events.isEmpty())
        RestController.awake(board)
        assertTrue("still remembers that the screen was held on", keepsOn())
    }

    @Test
    fun `a device without power past the end of the rest starts as usual`() {
        rest()
        app.getSharedPreferences("screen_rest", Context.MODE_PRIVATE).edit().putLong("wakeAt", 1L).commit()
        RestoreReceiver().onReceive(app, Intent(Intent.ACTION_BOOT_COMPLETED))
        assertTrue(alarms.scheduledAlarms.isEmpty())
        assertFalse(RestController.resting(app))
        RestController.wake(app)
        assertNull(opened())
    }

    @Test
    fun `a screen that stays off is lit again, one that came on is not`() {
        for (cameOn in listOf(false, true)) {
            screen(true)
            rest()
            pass(9_000)
            screen(false)
            RestController.wake(app)
            screen(cameOn)
            for (retry in 1..2) {
                ShadowPowerManager.clearWakeLocks()
                pass(3_100)
                assertEquals("try $retry", !cameOn, ShadowPowerManager.getLatestWakeLock() != null)
            }
            pass(20_000)
        }
    }

    @Test
    fun `without a Dart side listening the rest ends all the same`() {
        RestController.onEvent = null
        rest()
        RestController.awake(board)
        assertEquals(-1f, board.window.attributes.screenBrightness)
        rest()
        pass(9_000)
        screen(false)
        RestController.wake(app)
        assertNotNull(opened())
    }

    /** A board whose lock screen the test chooses. */
    class Locked : Activity() {
        val keyguard: KeyguardManager = mock(KeyguardManager::class.java)

        override fun getSystemService(name: String): Any? =
            if (name == KEYGUARD_SERVICE) keyguard else super.getSystemService(name)
    }

    @Test
    @Config(sdk = [28, 30, 34, 36])
    fun `a lock screen without a PIN goes, one with a PIN is left alone`() {
        for ((locked, secure, times) in listOf(
            Triple(true, false, 1), Triple(true, true, 0), Triple(false, false, 0),
        )) {
            val a = Robolectric.buildActivity(Locked::class.java).setup().get()
            `when`(a.keyguard.isKeyguardLocked).thenReturn(locked)
            `when`(a.keyguard.isDeviceSecure).thenReturn(secure)
            RestController.bright(a)
            verify(a.keyguard, times(times)).requestDismissKeyguard(a, null)
        }
    }

    @Test
    fun `a process that began during the rest brings the picture back too`() {
        fun left(resting: Boolean) {
            app.getSharedPreferences("screen_rest", Context.MODE_PRIVATE).edit().putBoolean("resting", resting).commit()
            board.window.attributes = board.window.attributes.apply { screenBrightness = 0f }
        }
        left(resting = true)
        RestController.awake(board)
        assertEquals(-1f, board.window.attributes.screenBrightness)
        left(resting = true)
        RestController.cancel(app, board)
        assertEquals(-1f, board.window.attributes.screenBrightness)
        left(resting = false)
        RestController.cancel(app, board)
        assertEquals("not ours", 0f, board.window.attributes.screenBrightness)
    }

    @Test
    fun `the app may be seen over a lock screen that the rest brings up`() {
        rest()
        if (android.os.Build.VERSION.SDK_INT >= 27) assertTrue(shadowOf(board).showWhenLocked)
    }

    @Test
    fun `an alarm clock the system refuses is replaced by the inexact alarms`() {
        val refusing = mock(AlarmManager::class.java)
        `when`(refusing.setAlarmClock(any(), any())).thenThrow(SecurityException("no"))
        if (android.os.Build.VERSION.SDK_INT >= 31) `when`(refusing.canScheduleExactAlarms()).thenReturn(true)
        val c = object : ContextWrapper(app) {
            override fun getApplicationContext() = this
            override fun getSystemService(name: String): Any? =
                if (name == ALARM_SERVICE) refusing else super.getSystemService(name)
        }
        val at = System.currentTimeMillis() + hour
        app.getSharedPreferences("screen_rest", Context.MODE_PRIVATE).edit().putLong("wakeAt", at).commit()
        RestController.restore(c)
        verify(refusing).setWindow(eq(AlarmManager.RTC_WAKEUP), eq(at), anyLong(), any())
        verify(refusing).setAndAllowWhileIdle(eq(AlarmManager.RTC_WAKEUP), eq(at), any())
    }

    @Test
    fun `after a rest the window belongs to the app again`() {
        app.getSystemService(DevicePolicyManager::class.java).removeActiveAdmin(admin)
        screensaver(true)
        rest()
        RestController.awake(board)
        assertTrue("as before the rest", keepsOn())
        board.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        board.window.attributes = board.window.attributes.apply { screenBrightness = 0.3f }
        RestController.seen(board)
        assertEquals(0.3f, board.window.attributes.screenBrightness)
        RestController.bright(board) // a wake that comes later
        assertFalse("the app let go of it meanwhile", keepsOn())
        board.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        RestController.bright(board)
        assertTrue("the app holds it now", keepsOn())
    }

    @Test
    fun `a wake may switch the screen on, for a minute`() {
        RestController.turnScreenOnFor(board, Intent().putExtra(Launcher.EXTRA_WAKE, true))
        if (android.os.Build.VERSION.SDK_INT < 27) return
        assertTrue(shadowOf(board).turnScreenOn)
        assertTrue(shadowOf(board).showWhenLocked)
        pass(61_000)
        assertFalse("later starts of the app do not", shadowOf(board).turnScreenOn)
    }
}
