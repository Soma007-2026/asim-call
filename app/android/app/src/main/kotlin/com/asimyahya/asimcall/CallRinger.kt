package com.asimyahya.asimcall

import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log

/**
 * Rings for an incoming call while the app is in front (the full-screen
 * call notification does the ringing when it is not).
 *
 * Plays the phone's own ringtone and vibrates, following the phone's
 * settings: silent mode → nothing, vibrate mode → vibration only, and
 * Do Not Disturb is never overridden (the ringtone stream is muted by the
 * system, and we skip vibration while an interruption filter is active).
 */
object CallRinger {
    private const val TAG = "CallRinger"
    private var ringtone: Ringtone? = null
    private var vibrator: Vibrator? = null
    private val handler = Handler(Looper.getMainLooper())
    private var restart: Runnable? = null

    @Synchronized
    fun start(context: Context) {
        stop()
        val app = context.applicationContext
        val audio = app.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val dnd = nm.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL &&
            nm.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_UNKNOWN
        val mode = audio.ringerMode
        if (mode == AudioManager.RINGER_MODE_NORMAL) playRingtone(app)
        if (!dnd && mode != AudioManager.RINGER_MODE_SILENT) vibrate(app)
    }

    @Synchronized
    fun stop() {
        restart?.let { handler.removeCallbacks(it) }
        restart = null
        try {
            ringtone?.stop()
        } catch (_: Exception) {
        }
        ringtone = null
        try {
            vibrator?.cancel()
        } catch (_: Exception) {
        }
        vibrator = null
    }

    private fun playRingtone(app: Context) {
        try {
            val uri = RingtoneManager.getActualDefaultRingtoneUri(app, RingtoneManager.TYPE_RINGTONE)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                ?: return
            val r = RingtoneManager.getRingtone(app, uri) ?: return
            r.audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) r.isLooping = true
            r.play()
            ringtone = r
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
                // no setLooping before Android 9: start it again when it stops
                val loop = object : Runnable {
                    override fun run() {
                        val cur = ringtone ?: return
                        if (!cur.isPlaying) cur.play()
                        handler.postDelayed(this, 1000)
                    }
                }
                restart = loop
                handler.postDelayed(loop, 1000)
            }
        } catch (e: Exception) {
            Log.w(TAG, "ringtone failed", e)
        }
    }

    private fun vibrate(app: Context) {
        try {
            val v = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (app.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                app.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            if (!v.hasVibrator()) return
            val pattern = longArrayOf(0, 800, 800) // vibrate 0.8 s, pause 0.8 s, repeat
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                @Suppress("DEPRECATION")
                v.vibrate(VibrationEffect.createWaveform(pattern, 0), attrs)
            } else {
                @Suppress("DEPRECATION")
                v.vibrate(pattern, 0)
            }
            vibrator = v
        } catch (e: Exception) {
            Log.w(TAG, "vibration failed", e)
        }
    }
}
