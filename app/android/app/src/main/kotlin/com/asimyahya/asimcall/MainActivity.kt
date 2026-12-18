package com.asimyahya.asimcall

import android.app.PictureInPictureParams
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.util.Log
import android.util.Rational
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * "asimcall/call" channel:
 *  - startService / stopService: ongoing-call foreground service
 *  - setPipEnabled / enterPip / isPipSupported: picture-in-picture
 *  - startRinging / stopRinging: incoming-call ringtone + vibration (CallRinger)
 * Calls back into Dart with "pipChanged" (bool) and "hangup".
 */
class MainActivity : FlutterActivity() {

    companion object {
        var channel: MethodChannel? = null
        private const val TAG = "MainActivity"
    }

    private var pipEnabled = false
    private var pipVideo = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "asimcall/call")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> {
                    try {
                        val intent = Intent(this, CallService::class.java)
                            .putExtra("title", call.argument<String>("title"))
                            .putExtra("text", call.argument<String>("text"))
                            .putExtra("hangup", call.argument<String>("hangup"))
                            .putExtra("video", call.argument<Boolean>("video") ?: false)
                        ContextCompat.startForegroundService(this, intent)
                        result.success(true)
                    } catch (e: Exception) {
                        Log.w(TAG, "startService failed", e)
                        result.success(false)
                    }
                }
                "stopService" -> {
                    stopService(Intent(this, CallService::class.java))
                    result.success(true)
                }
                "setPipEnabled" -> {
                    pipEnabled = call.argument<Boolean>("enabled") ?: false
                    pipVideo = call.argument<Boolean>("video") ?: false
                    if (pipSupported() && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            setPictureInPictureParams(pipParams())
                        } catch (e: Exception) {
                            Log.w(TAG, "setPictureInPictureParams failed", e)
                        }
                    }
                    result.success(true)
                }
                "startRinging" -> {
                    CallRinger.start(this)
                    result.success(true)
                }
                "stopRinging" -> {
                    CallRinger.stop()
                    result.success(true)
                }
                "enterPip" -> result.success(enterPip())
                "isPipSupported" -> result.success(pipSupported())
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        CallRinger.stop()
        channel?.setMethodCallHandler(null)
        channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun pipSupported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    @RequiresApi(Build.VERSION_CODES.O)
    private fun pipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(if (pipVideo) Rational(9, 16) else Rational(1, 1))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Android 12+: go to PiP automatically when the user leaves the app
            builder.setAutoEnterEnabled(pipEnabled)
            builder.setSeamlessResizeEnabled(pipVideo)
        }
        return builder.build()
    }

    private fun enterPip(): Boolean {
        if (!pipSupported() || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            enterPictureInPictureMode(pipParams())
        } catch (e: Exception) {
            Log.w(TAG, "enterPictureInPictureMode failed", e)
            false
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Android 8–11 has no auto-enter: do it when the user presses Home.
        if (pipEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            enterPip()
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        channel?.invokeMethod("pipChanged", isInPictureInPictureMode)
    }
}
