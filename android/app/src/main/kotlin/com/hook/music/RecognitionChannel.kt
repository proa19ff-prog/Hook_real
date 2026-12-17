package com.hook.music

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** A single, foreground-only microphone sample. No recording survives a session. */
class RecognitionChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "hook/recognition")
    private val handler = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private var recorder: MediaRecorder? = null
    private var file: File? = null
    private val finish = Runnable { complete(null) }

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

    @Suppress("DEPRECATION")
    private fun record() {
        try {
            val clip = File.createTempFile("hook-sample-", ".m4a", activity.cacheDir)
            file = clip
            val mic = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(activity) else MediaRecorder()
            recorder = mic
            mic.setAudioSource(MediaRecorder.AudioSource.MIC)
            mic.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            mic.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            mic.setAudioSamplingRate(44100)
            mic.setAudioEncodingBitRate(96000)
            mic.setOutputFile(clip.absolutePath)
            mic.prepare()
            mic.start()
            handler.postDelayed(finish, 7000)
        } catch (_: Exception) {
            complete("unavailable")
        }
    }

    private fun complete(error: String?) {
        val result = pending ?: return
        pending = null
        handler.removeCallbacks(finish)
        val mic = recorder
        recorder = null
        val clip = file
        file = null
        val bytes = try {
            mic?.stop()
            if (error == null) clip?.readBytes() else null
        } catch (_: Exception) {
            null
        } finally {
            runCatching { mic?.release() }
            clip?.delete()
        }
        if (bytes != null && bytes.isNotEmpty()) result.success(bytes)
        else result.error(error ?: "unavailable", null, null)
    }

    fun cancel() = complete("cancelled")

    fun close() {
        cancel()
        channel.setMethodCallHandler(null)
    }

    companion object { const val REQUEST = 7321 }
}
