package dev.recepteksi.screen_rest

import android.app.Activity
import android.app.admin.DeviceAdminReceiver
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager

/**
 * Android lets an ordinary app switch the screen off only as a device administrator with the
 * single "lock the screen" power. The app declares this receiver itself (README): some stores do
 * not want it, and without it [available] is false and the rest keeps a dark picture.
 *
 * Android remembers the power by the receiver's name. An app that already had such a receiver keeps
 * its users' permission by declaring its old name, as an empty subclass of this.
 */
open class ScreenOffAdmin : DeviceAdminReceiver() {
    companion object {
        /** The receiver the app declared: this class, or its own subclass. */
        private fun component(c: Context): ComponentName = c.packageManager.queryBroadcastReceivers(
            Intent(ACTION_DEVICE_ADMIN_ENABLED).setPackage(c.packageName), 0,
        ).firstOrNull()?.activityInfo?.let { ComponentName(it.packageName, it.name) }
            ?: ComponentName(c, ScreenOffAdmin::class.java)

        private fun manager(c: Context): DevicePolicyManager? =
            c.getSystemService(DevicePolicyManager::class.java)

        fun available(c: Context): Boolean = try {
            c.packageManager.getReceiverInfo(component(c), 0)
            c.packageManager.hasSystemFeature(PackageManager.FEATURE_DEVICE_ADMIN) && manager(c) != null
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }

        fun active(c: Context): Boolean =
            available(c) && manager(c)?.isAdminActive(component(c)) == true

        /** Android's own page; false when there is nothing to allow or the firmware lacks it. */
        fun ask(a: Activity, explanation: String): Boolean {
            if (!available(a) || active(a)) return false
            return try {
                a.startActivity(
                    Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
                        .putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, component(a))
                        .putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION, explanation)
                )
                true
            } catch (_: Exception) {
                false
            }
        }

        fun release(c: Context) {
            if (active(c)) manager(c)?.removeActiveAdmin(component(c))
        }

        fun screenOff(c: Context) {
            try {
                if (active(c)) manager(c)?.lockNow()
            } catch (_: SecurityException) {
                // Taken back this moment: the picture stays dark.
            }
        }
    }
}
