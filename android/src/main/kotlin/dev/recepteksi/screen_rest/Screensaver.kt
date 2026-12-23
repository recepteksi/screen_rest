package dev.recepteksi.screen_rest

import android.content.Context
import android.content.res.Resources
import android.provider.Settings

/**
 * The device's own screensaver (photos, on a Google TV). It starts when the screen timeout runs
 * out, takes the place of a dark app and lights the room. An app that only darkens its picture has
 * to hold the screen on to keep it away; without one the timeout switches the screen off for good.
 */
internal object Screensaver {
    /** Whether it starts by itself. True when that cannot be told: a dark picture is certain. */
    fun starts(c: Context): Boolean =
        on(c, "screensaver_enabled", "config_dreamsEnabledByDefault") &&
            on(c, "screensaver_activate_on_sleep", "config_dreamsActivatedOnSleepByDefault")

    /** The user's choice, else what the device was made with. */
    private fun on(c: Context, setting: String, factory: String): Boolean = try {
        val res = Resources.getSystem()
        val id = res.getIdentifier(factory, "bool", "android")
        val made = if (id != 0 && res.getBoolean(id)) 1 else 0
        Settings.Secure.getInt(c.contentResolver, setting, made) != 0
    } catch (_: Exception) {
        true
    }
}
