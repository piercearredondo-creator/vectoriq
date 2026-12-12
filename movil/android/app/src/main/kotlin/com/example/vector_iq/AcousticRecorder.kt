package com.example.vector_iq

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread

internal class AcousticRecorder : Service() {
    private class Capture(val result: MethodChannel.Result) {
        @Volatile var cancelled = false
    }

    private var running: Capture? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_CANCEL) {
            running?.cancelled = true
            if (running == null) stopSelf()
            return START_NOT_STICKY
        }
        if (running != null) return START_NOT_STICKY
        val capture = pending
        if (capture == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            val notice = recordingNotice()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTICE_ID, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(NOTICE_ID, notice)
            }
        } catch (_: RuntimeException) {
            finish(capture, null, "start_failed")
            return START_NOT_STICKY
        }
        running = capture
        thread(name = "VectorIQ-WAV") {
            val bytes = runCatching { captureWav(capture) }.getOrNull()
            main.post { finish(capture, bytes) }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running?.cancelled = true
        super.onDestroy()
    }

    private fun finish(capture: Capture, bytes: ByteArray?, failure: String = "audio_error") {
        running = null
        pending = null
        @Suppress("DEPRECATION")
        stopForeground(true)
        stopSelf()
        when {
            capture.cancelled -> capture.result.error("cancelled", "Grabación cancelada.", null)
            bytes == null -> capture.result.error(failure, "No se pudo activar el micrófono.", null)
            else -> capture.result.success(bytes)
        }
    }

    @Suppress("DEPRECATION")
    private fun recordingNotice(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Grabación de zumbido", NotificationManager.IMPORTANCE_LOW)
            )
            Notification.Builder(this, CHANNEL_ID)
        } else Notification.Builder(this)
        val cancel = PendingIntent.getService(
            this, NOTICE_ID, Intent(this, AcousticRecorder::class.java).setAction(ACTION_CANCEL),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle("VectorIQ está grabando")
            .setContentText("El micrófono se apaga al terminar los 4 segundos.")
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, "Cancelar", cancel).build())
            .build()
    }

    @SuppressLint("MissingPermission") // Checked immediately before starting this capture.
    private fun captureWav(capture: Capture): ByteArray {
        check(!capture.cancelled)
        val sampleRate = 16000
        val data = ByteArray(sampleRate * 2 * 4)
        val channel = AudioFormat.CHANNEL_IN_MONO
        val encoding = AudioFormat.ENCODING_PCM_16BIT
        val minimum = AudioRecord.getMinBufferSize(sampleRate, channel, encoding)
        check(minimum > 0)
        val audioManager = getSystemService(AudioManager::class.java)
        val sources = buildList {
            if (audioManager.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED) == "true") {
                add(MediaRecorder.AudioSource.UNPROCESSED)
            }
            add(MediaRecorder.AudioSource.VOICE_RECOGNITION)
            add(MediaRecorder.AudioSource.MIC)
        }
        val recorder = sources.firstNotNullOfOrNull { source ->
            val candidate = runCatching {
                AudioRecord(source, sampleRate, channel, encoding, maxOf(minimum, 3200))
            }.getOrNull() ?: return@firstNotNullOfOrNull null
            if (candidate.state == AudioRecord.STATE_INITIALIZED) {
                candidate
            } else {
                candidate.release()
                null
            }
        } ?: error("No audio input available")
        try {
            check(!capture.cancelled && recorder.state == AudioRecord.STATE_INITIALIZED)
            recorder.startRecording()
            check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            var offset = 0
            val deadline = SystemClock.elapsedRealtime() + 6000
            while (offset < data.size) {
                check(!capture.cancelled && SystemClock.elapsedRealtime() < deadline)
                val read = recorder.read(data, offset, minOf(1600, data.size - offset), AudioRecord.READ_NON_BLOCKING)
                check(read >= 0)
                if (read == 0) Thread.sleep(10)
                offset += read
            }
        } finally {
            try {
                if (recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING) recorder.stop()
            } finally {
                recorder.release()
            }
        }

        return ByteBuffer.allocate(44 + data.size).order(ByteOrder.LITTLE_ENDIAN)
            .put("RIFF".toByteArray(Charsets.US_ASCII)).putInt(36 + data.size)
            .put("WAVEfmt ".toByteArray(Charsets.US_ASCII)).putInt(16)
            .putShort(1).putShort(1).putInt(sampleRate).putInt(sampleRate * 2)
            .putShort(2).putShort(16).put("data".toByteArray(Charsets.US_ASCII))
            .putInt(data.size).put(data).array()
    }

    companion object {
        private const val NOTICE_ID = 182
        private const val CHANNEL_ID = "vectoriq_acoustic"
        private const val ACTION_CANCEL = "vectoriq.acoustic.CANCEL"
        private var pending: Capture? = null

        fun register(activity: Activity, messenger: BinaryMessenger, isVisible: () -> Boolean) {
            MethodChannel(messenger, "vectoriq/acoustic").setMethodCallHandler { call, result ->
                when (call.method) {
                    "record" -> when {
                        !isVisible() -> result.error("start_failed", "Abre VectorIQ para iniciar la grabación.", null)
                        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED ->
                            result.error("microphone_denied", "Permite el micrófono para grabar.", null)
                        pending != null -> result.error("busy", "Hay una grabación en curso.", null)
                        else -> {
                            pending = Capture(result)
                            try {
                                val intent = Intent(activity, AcousticRecorder::class.java)
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    activity.startForegroundService(intent)
                                } else {
                                    activity.startService(intent)
                                }
                            } catch (_: RuntimeException) {
                                pending = null
                                result.error("start_failed", "Abre VectorIQ para iniciar la grabación.", null)
                            }
                        }
                    }
                    "cancel" -> {
                        pending?.cancelled = true
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }
}
