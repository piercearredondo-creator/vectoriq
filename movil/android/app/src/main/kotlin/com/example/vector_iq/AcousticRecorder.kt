package com.example.vector_iq

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread

internal class AcousticRecorder(
    private val activity: Activity,
    private val isVisible: () -> Boolean,
) {
    private class Capture {
        @Volatile var cancelled = false
    }

    private var active: Capture? = null

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "vectoriq/acoustic").setMethodCallHandler { call, result ->
            when (call.method) {
                "record" -> record(result)
                "cancel" -> { cancel(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    fun cancel() {
        active?.cancelled = true
    }

    private fun record(result: MethodChannel.Result) {
        if (!isVisible()) {
            result.error("cancelled", "La pantalla de grabación debe estar visible.", null)
            return
        }
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            result.error("microphone_denied", "Permite el micrófono para grabar.", null)
            return
        }
        if (active != null) {
            result.error("busy", "Hay una grabación en curso.", null)
            return
        }
        val capture = Capture()
        active = capture
        thread(name = "VectorIQ-WAV") {
            val bytes = runCatching { captureWav(capture) }.getOrNull()
            activity.runOnUiThread {
                active = null
                when {
                    capture.cancelled -> result.error("cancelled", "Grabación cancelada.", null)
                    bytes == null -> result.error("audio_error", "No se pudo grabar con el micrófono.", null)
                    else -> result.success(bytes)
                }
            }
        }
    }

    @SuppressLint("MissingPermission") // Checked immediately before starting this capture.
    private fun captureWav(capture: Capture): ByteArray {
        val sampleRate = 16000
        val data = ByteArray(sampleRate * 2 * 4)
        val channel = AudioFormat.CHANNEL_IN_MONO
        val encoding = AudioFormat.ENCODING_PCM_16BIT
        val minimum = AudioRecord.getMinBufferSize(sampleRate, channel, encoding)
        check(minimum > 0)
        val recorder = AudioRecord(MediaRecorder.AudioSource.MIC, sampleRate, channel, encoding, maxOf(minimum, 3200))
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
}
