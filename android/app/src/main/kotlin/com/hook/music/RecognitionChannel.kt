package com.hook.music

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import kotlin.math.abs

/** A single, foreground-only microphone sample. No recording survives a session. */
class RecognitionChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "hook/recognition")
    private val handler = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private val worker = Executors.newSingleThreadExecutor()
    @Volatile private var generation = 0
    private val timeout = Runnable { complete("unavailable") }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "cancel" -> {
                    complete("cancelled")
                    result.success(null)
                }
                "sample" -> {
                    if (pending != null) {
                        result.error("busy", null, null)
                    } else {
                        pending = result
                        generation++
                        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                            PackageManager.PERMISSION_GRANTED) {
                            record()
                        } else {
                            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun permission(granted: Boolean) {
        if (pending == null) return
        if (granted) record() else complete("denied")
    }

    private fun record() {
        val session = generation
        handler.postDelayed(timeout, 15000)
        worker.execute {
            val pcm = runCatching { capture(session) }.getOrNull()
            handler.post {
                if (generation == session) {
                    if (pcm == null) complete("unavailable") else complete(null, pcm)
                }
            }
        }
    }

    private fun capture(session: Int): ByteArray? {
        val input = AudioFormat.CHANNEL_IN_MONO
        val encoding = AudioFormat.ENCODING_PCM_16BIT
        val min = AudioRecord.getMinBufferSize(RATE, input, encoding)
        if (min <= 0) return null
        // Avoid speech enhancement suppressing the music. Some devices only
        // support the generic mic, so fall back when initialization fails.
        for (source in listOf(MediaRecorder.AudioSource.VOICE_RECOGNITION, MediaRecorder.AudioSource.MIC)) {
            if (generation != session) return null
            val mic = runCatching {
                AudioRecord(source, RATE, input, encoding, maxOf(min * 2, RATE / 2))
            }.getOrNull() ?: continue
            try {
                if (mic.state != AudioRecord.STATE_INITIALIZED) continue
                mic.startRecording()
                if (mic.recordingState != AudioRecord.RECORDSTATE_RECORDING) continue
                val pcm = ByteArray(RATE * 2 * SECONDS)
                val block = ShortArray(RATE / 10)
                var offset = 0
                var partialSent = false
                while (offset < pcm.size && generation == session) {
                    val count = mic.read(block, 0, minOf(block.size, (pcm.size - offset) / 2))
                    if (count <= 0) return null
                    var peak = 0
                    for (i in 0 until count) {
                        val sample = block[i].toInt()
                        peak = maxOf(peak, abs(sample))
                        pcm[offset++] = sample.toByte()
                        pcm[offset++] = (sample shr 8).toByte()
                    }
                    if (!partialSent && offset >= RATE * 2 * PARTIAL_SECONDS) {
                        partialSent = true
                        val partial = pcm.copyOf(RATE * 2 * PARTIAL_SECONDS)
                        handler.post {
                            if (generation == session) channel.invokeMethod("partial", partial)
                        }
                    }
                    val level = peak / 32768.0
                    handler.post {
                        if (generation == session) channel.invokeMethod("level", level)
                    }
                }
                return if (generation == session) pcm else null
            } catch (_: IllegalStateException) {
                // Retry the generic source if this device can't start the first.
            } finally {
                mic.release()
            }
        }
        return null
    }

    private fun complete(error: String?, bytes: ByteArray? = null) {
        val result = pending ?: return
        pending = null
        generation++
        handler.removeCallbacks(timeout)
        if (error == null) result.success(bytes) else result.error(error, null, null)
    }

    fun cancel() = complete("cancelled")

    fun close() {
        cancel()
        worker.shutdown()
        channel.setMethodCallHandler(null)
    }

    companion object {
        const val REQUEST = 7321
        private const val RATE = 16000
        private const val SECONDS = 11
        private const val PARTIAL_SECONDS = 5
    }
}
