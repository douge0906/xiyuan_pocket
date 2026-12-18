package icu.wxxydouge.wxxy_pocket

import android.Manifest.permission.ACCESS_COARSE_LOCATION
import android.Manifest.permission.ACCESS_FINE_LOCATION
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.Uri
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** 开屏与地图共用前台权限。这里只查授权与系统开关，不读取坐标。 */
internal class CampusLocationPermission(private val activity: Activity) {
    private val code = 4713
    private var pending: ((String) -> Unit)? = null

    fun register(engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        engine.platformViewsController.registry.registerViewFactory(
            "wxxy/campus_navigation", CampusNavigationFactory(this, messenger)
        )
        MethodChannel(messenger, "wxxy/campus_location").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(status())
                "request" -> request { result.success(it) }
                "settings" -> result.success(settings(call.arguments == "off"))
                else -> result.notImplemented()
            }
        }
    }

    fun enabled(): Boolean = runCatching {
        val manager = activity.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        LocationManagerCompat.isLocationEnabled(manager)
    }.getOrDefault(false)

    private fun granted(name: String) =
        ContextCompat.checkSelfPermission(activity, name) == PackageManager.PERMISSION_GRANTED

    fun precise() = granted(ACCESS_FINE_LOCATION)

    private fun status() = when {
        precise() -> if (enabled()) "granted" else "off"
        granted(ACCESS_COARSE_LOCATION) -> "approximate"
        else -> "denied"
    }

    fun request(done: (String) -> Unit) {
        val state = status()
        if (state != "denied") return done(state)
        if (pending != null || activity.isFinishing || activity.isDestroyed) return done("busy")
        pending = done
        try {
            ActivityCompat.requestPermissions(
                activity, arrayOf(ACCESS_COARSE_LOCATION, ACCESS_FINE_LOCATION), code
            )
        } catch (_: RuntimeException) {
            pending = null
            done("denied")
        }
    }

    fun finish(requestCode: Int): Boolean {
        if (requestCode != code) return false
        val complete = pending
        pending = null
        val state = status()
        val blocked = state == "denied" &&
            !ActivityCompat.shouldShowRequestPermissionRationale(activity, ACCESS_FINE_LOCATION)
        complete?.invoke(if (blocked) "blocked" else state)
        return true
    }

    fun settings(system: Boolean): Boolean = runCatching {
        val intent = if (system) Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
        else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + activity.packageName))
        activity.startActivity(intent)
        true
    }.getOrDefault(false)
}
