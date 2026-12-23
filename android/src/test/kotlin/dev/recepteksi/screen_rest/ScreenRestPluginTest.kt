package dev.recepteksi.screen_rest

import android.app.Activity
import android.app.AlarmManager
import android.app.Application
import android.app.KeyguardManager
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.plugin.common.PluginRegistry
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
import org.robolectric.android.controller.ActivityController
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowAlarmManager
import org.robolectric.shadows.ShadowLog
import org.robolectric.shadows.ShadowLooper
import org.robolectric.shadows.ShadowPowerManager
import org.robolectric.shadows.ShadowSettings
import org.robolectric.shadows.ShadowWindowManagerImpl
import java.util.concurrent.TimeUnit

/** The answers Dart gets, and what a rest does when the app comes and goes. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 26, 27, 28, 29, 30, 31, 33, 34, 35, 36], application = Application::class)
class ScreenRestPluginTest {
    private val app: Application get() = RuntimeEnvironment.getApplication()
    private val admins get() = shadowOf(app.getSystemService(DevicePolicyManager::class.java))
    private val alarms get() = app.getSystemService(AlarmManager::class.java)
    private val plugin = ScreenRestPlugin()
    private val dart by lazy { FlutterSide(app, plugin) }
    private lateinit var screen: ActivityController<Activity>
    private val rest = mapOf("ms" to 3_600_000L, "offAfterMs" to 5_000L)

    @Before
    fun aBoard() {
        shadowOf(app.packageManager).setSystemFeature(PackageManager.FEATURE_DEVICE_ADMIN, true)
        ShadowAlarmManager.setCanScheduleExactAlarms(true)
        ShadowPowerManager.clearWakeLocks()
        ShadowSettings.setCanDrawOverlays(false)
        light(true)
        screen = Robolectric.buildActivity(Activity::class.java).setup()
    }

    @After
    fun nothingLeftOver() {
        dart.call("cancel")
        plugin.onDetachedFromEngine(dart.binding)
    }

    private fun light(on: Boolean) =
        shadowOf(app.getSystemService(PowerManager::class.java)).turnScreenOn(on)

    private fun attach() = plugin.onAttachedToActivity(dart.on(screen.get()))

    private fun allow() = admins.setActiveAdmin(ComponentName(app, ScreenOffAdmin::class.java))

    private fun brightness() = screen.get().window.attributes.screenBrightness

    private fun pass(ms: Long) = ShadowLooper.idleMainLooper(ms, TimeUnit.MILLISECONDS)

    private fun off() = app.getSystemService(KeyguardManager::class.java).isKeyguardLocked

    private fun support() = dart.call("support") as Map<*, *>

    private fun opened(): Intent? = shadowOf(app).nextStartedActivity

    @Test
    fun `what the device can do changes with what is allowed`() {
        assertEquals("needsPermission", support()["screenOff"])
        allow()
        assertEquals("yes", support()["screenOff"])
        shadowOf(app.packageManager).setSystemFeature(PackageManager.FEATURE_DEVICE_ADMIN, false)
        assertEquals("a TV without device administrators", "no", support()["screenOff"])
        assertEquals(true, support()["exactWake"])
        val old = RuntimeEnvironment.getApiLevel() < 29
        assertEquals(if (old) "yes" else "needsPermission", support()["wake"])
        ShadowSettings.setCanDrawOverlays(true)
        assertEquals("yes", support()["wake"])
        ShadowAlarmManager.setCanScheduleExactAlarms(false)
        assertEquals(RuntimeEnvironment.getApiLevel() < 31, support()["exactWake"])
        assertEquals(FlutterSide.NOTHING, dart.call("sing"))
    }

    @Test
    fun `an app that did not declare the receiver cannot switch off`() {
        shadowOf(app.packageManager).removeReceiver(ComponentName(app, ScreenOffAdmin::class.java))
        assertEquals("no", support()["screenOff"])
        attach()
        assertEquals(false, dart.call("requestScreenOff", "why"))
    }

    @Test
    fun `a rest, a touch, and the end of it, told to Dart`() {
        assertEquals("error no_activity", dart.call("rest", rest))
        dart.call("interrupt")
        allow()
        attach()
        assertNull(dart.call("rest", rest))
        assertEquals(0f, brightness())
        dart.call("interrupt")
        assertEquals(-1f, brightness())
        assertEquals(listOf("interrupted"), dart.told)
        dart.call("rest", rest)
        pass(6_000)
        assertTrue(off())
        light(false)
        pass(3_600_000)
        assertEquals(listOf("interrupted", "woke"), dart.told)
    }

    @Test
    fun `cancelled, there is neither dark nor wake`() {
        allow()
        attach()
        dart.call("rest", rest)
        dart.call("cancel")
        pass(7_200_000)
        assertFalse(off())
        assertEquals(-1f, brightness())
        assertTrue(dart.told.isEmpty())
    }

    @Test
    fun `another app in front before the screen went off ends the rest`() {
        allow()
        attach()
        screen.pause().stop() // Not resting: nothing to end.
        assertTrue(dart.told.isEmpty())
        screen.restart().start().resume()
        dart.call("rest", rest)
        screen.pause().stop()
        assertEquals(listOf("interrupted"), dart.told)
        pass(10_000)
        assertFalse("somebody uses the device", off())
    }

    @Test
    fun `the app seen again during a rest is somebody there`() {
        allow()
        attach()
        dart.call("rest", rest)
        light(false)
        screen.pause().stop()
        assertTrue("the screen went off, nobody came", dart.told.isEmpty())
        light(true)
        screen.restart().start().resume()
        assertEquals(listOf("interrupted"), dart.told)
        assertEquals(-1f, brightness())
    }

    @Test
    fun `another screen of the app is not the board`() {
        attach()
        dart.call("rest", rest)
        Robolectric.buildActivity(Activity::class.java).setup().pause().stop().destroy()
        assertTrue(dart.told.isEmpty())
        assertEquals(0f, brightness())
        plugin.onActivitySaveInstanceState(screen.get(), Bundle())
    }

    @Test
    fun `a wake opens the app bright`() {
        attach()
        dart.call("rest", rest)
        val listener = dart.listeners.single() as PluginRegistry.NewIntentListener
        assertFalse(listener.onNewIntent(Intent()))
        assertEquals("not a wake", 0f, brightness())
        assertFalse(listener.onNewIntent(Intent().putExtra(Launcher.EXTRA_WAKE, true)))
        assertEquals(-1f, brightness())
        pass(61_000)
        plugin.onDetachedFromActivityForConfigChanges()
        assertTrue(dart.listeners.isEmpty())
        plugin.onReattachedToActivityForConfigChanges(dart.on(screen.get()))
        assertEquals(1, dart.listeners.size)
        plugin.onDetachedFromActivity()
        plugin.onDetachedFromActivity()
        assertFalse(plugin.onNewIntent(Intent().putExtra(Launcher.EXTRA_WAKE, true)))
    }

    @Test
    fun `the page for the power to switch off, and giving it back`() {
        assertEquals("no screen to open it from", false, dart.call("requestScreenOff", "why"))
        attach()
        assertEquals(true, dart.call("requestScreenOff", "why"))
        val page = opened()!!
        assertEquals(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN, page.action)
        assertEquals("why", page.getStringExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION))
        dart.call("releaseScreenOff")
        allow()
        assertEquals("already allowed", false, dart.call("requestScreenOff", "why"))
        dart.call("releaseScreenOff")
        assertEquals("needsPermission", support()["screenOff"])
        shadowOf(app).checkActivities(true)
        assertEquals("a firmware without the page", false, dart.call("requestScreenOff", "why"))
    }

    @Test
    fun `the page for the wake`() {
        assertEquals("no screen to open it from", false, dart.call("requestWake"))
        attach()
        val needed = RuntimeEnvironment.getApiLevel() >= 29
        assertEquals(needed, dart.call("requestWake"))
        if (!needed) return
        assertEquals("package:${app.packageName}", opened()!!.dataString)
        shadowOf(app).checkActivities(true)
        assertEquals("a TV without the page", false, dart.call("requestWake"))
        ShadowSettings.setCanDrawOverlays(true)
        assertEquals("already allowed", false, dart.call("requestWake"))
    }

    @Test
    fun `the alarm wakes, holds the CPU meanwhile, and a second one does nothing`() {
        attach()
        dart.call("rest", rest)
        light(false)
        WakeReceiver().onReceive(app, Intent())
        assertNotNull(ShadowPowerManager.getLatestWakeLock())
        WakeReceiver().onReceive(app, Intent())
        assertEquals(listOf("woke"), dart.told)
        pass(10_000)
        assertNotNull(opened())
    }

    @Test
    fun `only a start of the device sets the wake again`() {
        attach()
        dart.call("rest", rest)
        shadowOf(alarms).scheduledAlarms.toList().forEach { alarms.cancel(it.operation!!) }
        RestoreReceiver().onReceive(app, Intent("something else"))
        assertTrue(shadowOf(alarms).scheduledAlarms.isEmpty())
        RestoreReceiver().onReceive(app, Intent("android.intent.action.QUICKBOOT_POWERON"))
        assertFalse(shadowOf(alarms).scheduledAlarms.isEmpty())
    }

    @Test
    fun `an app without a screen to launch wakes without opening`() {
        val bare = object : ContextWrapper(app) {
            override fun getPackageManager(): PackageManager = app.createPackageContext("android", 0).packageManager
            override fun getPackageName() = "nobody.there"
        }
        Launcher.open(bare)
        pass(10_000)
        assertNull(opened())
    }

    @Test
    fun `with the permission a clear pixel lets the app open, and goes again`() {
        ShadowSettings.setCanDrawOverlays(true)
        fun windows() =
            (shadowOf(app.getSystemService(WindowManager::class.java)) as ShadowWindowManagerImpl).views.size
        val before = windows()
        Launcher.open(app)
        assertEquals(if (RuntimeEnvironment.getApiLevel() >= 26) 1 else 0, windows() - before)
        pass(9_000)
        assertEquals(before, windows())
        assertNotNull(opened())
    }

    @Test
    fun `a system that refuses everything is logged, and the rest still runs`() {
        val refusing = object : ContextWrapper(app) {
            override fun getSystemService(name: String): Any? =
                if (name == Context.POWER_SERVICE || name == Context.WINDOW_SERVICE) {
                    throw SecurityException("refused $name")
                } else super.getSystemService(name)
            override fun startActivity(i: Intent?) = throw SecurityException("refused")
        }
        ShadowSettings.setCanDrawOverlays(true)
        Launcher.open(refusing)
        pass(10_000)
        val said = ShadowLog.getLogsForTag("screen_rest").map { it.msg }
        assertTrue("$said", said.count { "opening the app" in it } == 3)
        if (RuntimeEnvironment.getApiLevel() >= 26) assertTrue("$said", said.any { "anchor" in it })
    }

    @Test
    fun `back from another app, a rest switches the screen off as ever`() {
        allow()
        attach()
        screen.pause().stop()
        screen.restart().start().resume()
        dart.call("rest", rest)
        pass(6_000)
        assertTrue(off())
        assertTrue("nobody came", dart.told.isEmpty())
    }

    @Test
    fun `a screensaver nobody can ask about is expected to come`() {
        val silent = object : ContextWrapper(app) {
            override fun getContentResolver(): android.content.ContentResolver = throw SecurityException("no")
        }
        assertTrue(Screensaver.starts(silent))
    }
}
