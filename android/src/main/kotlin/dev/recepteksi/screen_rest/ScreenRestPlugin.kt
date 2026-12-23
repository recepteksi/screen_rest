package dev.recepteksi.screen_rest

import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/** The channel to Dart, and the activity's comings and goings. */
class ScreenRestPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.NewIntentListener,
    Application.ActivityLifecycleCallbacks {
    private lateinit var channel: MethodChannel
    private lateinit var app: Context
    private var binding: ActivityPluginBinding? = null
    private var inFront = false
    private val activity: Activity? get() = binding?.activity
    private val tell: (String) -> Unit = { channel.invokeMethod(it, null) }

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        app = b.applicationContext
        channel = MethodChannel(b.binaryMessenger, "screen_rest")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        if (RestController.onEvent === tell) RestController.onEvent = null
    }

    override fun onAttachedToActivity(b: ActivityPluginBinding) {
        binding = b
        inFront = true
        RestController.onEvent = tell
        b.addOnNewIntentListener(this)
        b.activity.application.registerActivityLifecycleCallbacks(this)
        RestController.turnScreenOnFor(b.activity, b.activity.intent)
    }

    override fun onDetachedFromActivity() {
        binding?.removeOnNewIntentListener(this)
        activity?.application?.unregisterActivityLifecycleCallbacks(this)
        binding = null
        inFront = false
    }

    override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) =
        onAttachedToActivity(b)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onNewIntent(intent: Intent): Boolean {
        activity?.let { RestController.turnScreenOnFor(it, intent) }
        return false
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "support" -> result.success(support())
            "rest" -> {
                val a = activity
                if (a == null) {
                    result.error("no_activity", "A rest starts from the app's screen", null)
                } else {
                    RestController.rest(
                        a,
                        call.argument<Number>("ms")!!.toLong(),
                        call.argument<Number>("offAfterMs")!!.toLong(),
                    ) { inFront }
                    result.success(null)
                }
            }
            "interrupt" -> {
                activity?.let { RestController.awake(it) }
                result.success(null)
            }
            "cancel" -> {
                RestController.cancel(app, activity)
                result.success(null)
            }
            "requestScreenOff" -> result.success(
                activity?.let { ScreenOffAdmin.ask(it, call.arguments as String) } ?: false,
            )
            "releaseScreenOff" -> {
                ScreenOffAdmin.release(app)
                result.success(null)
            }
            "requestWake" -> result.success(askOverlay())
            else -> result.notImplemented()
        }
    }

    private fun support(): Map<String, Any> = mapOf(
        "screenOff" to when {
            ScreenOffAdmin.active(app) -> "yes"
            ScreenOffAdmin.available(app) -> "needsPermission"
            else -> "no"
        },
        "wake" to if (Launcher.allowed(app)) "yes" else "needsPermission",
        "exactWake" to RestController.exact(app),
    )

    private fun askOverlay(): Boolean {
        val a = activity ?: return false
        if (Launcher.allowed(a)) return false
        // Some TVs have only the list of apps, not the page of one.
        for (uri in listOf(Uri.parse("package:${a.packageName}"), null)) {
            val opened = attempt("the page for \"display over other apps\"", false) {
                a.startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, uri))
                true
            }
            if (opened) return true
        }
        return false
    }

    override fun onActivityResumed(a: Activity) {
        if (a !== activity) return
        inFront = true
        RestController.seen(a)
    }

    override fun onActivityStopped(a: Activity) {
        if (a !== activity) return
        inFront = false
        if (RestController.resting(a)) RestController.left(a)
    }

    override fun onActivityCreated(a: Activity, s: Bundle?) = Unit
    override fun onActivityStarted(a: Activity) = Unit
    override fun onActivityPaused(a: Activity) = Unit
    override fun onActivitySaveInstanceState(a: Activity, s: Bundle) = Unit
    override fun onActivityDestroyed(a: Activity) = Unit
}
