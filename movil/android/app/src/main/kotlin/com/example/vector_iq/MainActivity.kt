package com.example.vector_iq

import android.Manifest
import android.content.pm.PackageManager
import android.media.MediaDataSource
import android.media.MediaPlayer
import android.os.Build
import io.flutter.FlutterInjector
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
    private var demoPlayer: MediaPlayer? = null
    private val permissionHistory by lazy { getSharedPreferences("permission_history", MODE_PRIVATE) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AcousticRecorder.register(this, flutterEngine.dartExecutor.binaryMessenger) { visible }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vectoriq/demo_sound")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "play", "playRecording" -> {
                        stopDemoSound()
                        val player = MediaPlayer()
                        demoPlayer = player
                        try {
                            if (call.method == "playRecording") {
                                val recording = call.arguments as ByteArray
                                player.setDataSource(RecordingSource(recording))
                            } else {
                                val key = FlutterInjector.instance().flutterLoader()
                                    .getLookupKeyForAsset("assets/zumbido_demo.wav")
                                assets.openFd(key).use { source ->
                                    player.setDataSource(source.fileDescriptor, source.startOffset, source.length)
                                }
                            }
                            player.setOnCompletionListener { stopDemoSound() }
                            player.prepare()
                            player.start()
                            result.success(null)
                        } catch (_: Exception) {
                            stopDemoSound()
                            result.error("playback_failed", "No se pudo reproducir el audio.", null)
                        }
                    }
                    "stop" -> {
                        stopDemoSound()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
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
                            try {
                                requestPermissions(access.permissions, REQUEST_CODE)
                            } catch (_: RuntimeException) {
                                pending = null
                                result.error("permission_failed", "No se pudo solicitar el permiso.", null)
                            }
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
        stopDemoSound()
        super.onPause()
    }

    private fun stopDemoSound() {
        demoPlayer?.release()
        demoPlayer = null
    }

    private class RecordingSource(private val bytes: ByteArray) : MediaDataSource() {
        override fun getSize(): Long = bytes.size.toLong()

        override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
            if (size == 0) return 0
            if (position < 0 || position >= bytes.size) return -1
            val start = position.toInt()
            val count = minOf(size, bytes.size - start)
            bytes.copyInto(buffer, offset, start, start + count)
            return count
        }

        override fun close() = Unit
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
