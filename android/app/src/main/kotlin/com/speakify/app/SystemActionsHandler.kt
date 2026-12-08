package com.speakify.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.speech.tts.TextToSpeech
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Handles Android system integrations that benefit from direct native Intents
 * without pulling in bloated third-party permission plugins:
 *  - Battery optimization status check & settings launch
 *  - Android 13+ POST_NOTIFICATIONS runtime prompt for the media notification
 *  - Android TTS voice data installer (used when a document language voice is missing)
 */
class SystemActionsHandler(private val activity: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.speakify.app/system_actions"
        private const val REQ_POST_NOTIFICATIONS = 4102
    }

    private var pendingNotificationResult: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isIgnoringBatteryOptimizations" -> {
                val pm = activity.getSystemService(Context.POWER_SERVICE) as PowerManager
                result.success(pm.isIgnoringBatteryOptimizations(activity.packageName))
            }

            "openBatteryOptimizationSettings" -> {
                val opened = openBatterySettings()
                result.success(opened)
            }

            "requestNotificationPermission" -> {
                requestNotificationPermission(result)
            }

            "openTtsDataInstaller" -> {
                val opened = launchTtsInstaller()
                result.success(opened)
            }

            else -> result.notImplemented()
        }
    }

    fun handlePermissionsResult(
        requestCode: Int,
        grantResults: IntArray
    ): Boolean {
        if (requestCode != REQ_POST_NOTIFICATIONS) return false
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingNotificationResult?.success(granted)
        pendingNotificationResult = null
        return true
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }

        val alreadyGranted = ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED

        if (alreadyGranted) {
            result.success(true)
            return
        }

        pendingNotificationResult = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQ_POST_NOTIFICATIONS
        )
    }

    /**
     * Opens Android's standard Battery Optimization Settings screen.
     * Uses ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS (not REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
     * so the app requires no Play-Store-restricted permission while still letting the user
     * exempt Speakify from aggressive OEM background killing.
     */
    private fun openBatterySettings(): Boolean {
        val batteryIntent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            activity.startActivity(batteryIntent)
            true
        } catch (_: Exception) {
            // Fallback to Speakify's App Info screen where Battery settings always live.
            try {
                val appInfoIntent = Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", activity.packageName, null)
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                activity.startActivity(appInfoIntent)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun launchTtsInstaller(): Boolean {
        val installIntent = Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            activity.startActivity(installIntent)
            true
        } catch (_: Exception) {
            // Fallback to general Android TTS settings screen if engine lacks installer activity.
            try {
                val settingsIntent = Intent("com.android.settings.TTS_SETTINGS").apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                activity.startActivity(settingsIntent)
                true
            } catch (_: Exception) {
                false
            }
        }
    }
}
