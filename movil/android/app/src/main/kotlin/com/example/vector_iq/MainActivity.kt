package com.example.vector_iq

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private enum class Access(val permissions: Array<String>) {
        CAMERA(arrayOf(Manifest.permission.CAMERA)),
        LOCATION(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)),
        MICROPHONE(arrayOf(Manifest.permission.RECORD_AUDIO)),
        NOTIFICATIONS(arrayOf(Manifest.permission.POST_NOTIFICATIONS))
    }

    private var pending: Pair<Access, MethodChannel.Result>? = null
    private var visible = false
    private val permissionHistory by lazy { getSharedPreferences("permission_history", MODE_PRIVATE) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AcousticRecorder.register(this, flutterEngine.dartExecutor.binaryMessenger) { visible }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vectoriq/config")
            .setMethodCallHandler { call, result ->
                if (call.method == "firebaseConfigured") {
                    result.success(resources.getIdentifier("google_app_id", "string", packageName) != 0)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vectoriq/permissions")
            .setMethodCallHandler { call, result ->
                val access = when (call.argument<String>("permission")) {
                    "camera" -> Access.CAMERA
                    "location" -> Access.LOCATION
                    "microphone" -> Access.MICROPHONE
                    "notifications" -> Access.NOTIFICATIONS
                    else -> null
                }
                when {
                    access == null -> result.error("invalid_permission", "Unknown permission", null)
                    call.method == "status" -> result.success(status(access))
                    call.method != "request" -> result.notImplemented()
                    pending != null -> result.error("request_pending", "Permission request in progress", null)
                    else -> {
                        val current = status(access)
                        if (current == "denied") {
                            pending = access to result
                            requestPermissions(access.permissions, REQUEST_CODE)
                        } else {
                            result.success(current)
                        }
                    }
                }
            }
    }

    override fun onResume() {
        super.onResume()
        visible = true
    }

    override fun onPause() {
        visible = false
        super.onPause()
    }

    private fun status(access: Access): String {
        if (access == Access.NOTIFICATIONS && Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return "granted"
        }
        if (checkSelfPermission(access.permissions.first()) == PackageManager.PERMISSION_GRANTED) {
            clearBlock(access)
            return "granted"
        }
        if (access == Access.LOCATION &&
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        ) {
            clearBlock(access)
            return "approximate"
        }
        return if (
            permissionHistory.getBoolean(access.name, false) &&
            access.permissions.none { shouldShowRequestPermissionRationale(it) }
        ) "settings" else "denied"
    }

    private fun clearBlock(access: Access) {
        if (permissionHistory.getBoolean(access.name, false)) {
            permissionHistory.edit().remove(access.name).apply()
        }
    }

    @Suppress("DEPRECATION")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_CODE) return
        val (access, response) = pending ?: return
        pending = null
        if (grantResults.isNotEmpty()) {
            val blocked = grantResults.none { it == PackageManager.PERMISSION_GRANTED } &&
                access.permissions.none { shouldShowRequestPermissionRationale(it) }
            permissionHistory.edit().putBoolean(access.name, blocked).apply()
        }
        response.success(status(access))
    }

    private companion object {
        const val REQUEST_CODE = 17031
    }
}
