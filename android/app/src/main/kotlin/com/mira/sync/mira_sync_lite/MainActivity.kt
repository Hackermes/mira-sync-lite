package com.mira.sync.mira_sync_lite

import android.content.BroadcastReceiver
import android.content.IntentFilter
import android.webkit.MimeTypeMap
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val INSTALLER_CHANNEL = "com.mira.sync.mira_sync_lite/installer"
    private val BACKGROUND_CHANNEL = "com.mira.sync.mira_sync_lite/background"
    
    private var backgroundMethodChannel: MethodChannel? = null

    private val otpReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                "com.mira.sync.OTP_RECEIVED" -> {
                    val otp = intent.getStringExtra("otp")
                    if (otp != null) {
                        runOnUiThread {
                            backgroundMethodChannel?.invokeMethod("otpReceived", mapOf("otp" to otp))
                        }
                    }
                }
                "com.mira.sync.CLIPBOARD_SYNCED" -> {
                    val text = intent.getStringExtra("text")
                    if (text != null) {
                        runOnUiThread {
                            backgroundMethodChannel?.invokeMethod("clipboardSynced", mapOf("text" to text))
                        }
                    }
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        // Register local broadcast receiver for background OTP and clipboard syncs
        val filter = IntentFilter().apply {
            addAction("com.mira.sync.OTP_RECEIVED")
            addAction("com.mira.sync.CLIPBOARD_SYNCED")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(otpReceiver, filter, Context.RECEIVER_EXPORTED)
        } else {
            registerReceiver(otpReceiver, filter)
        }

        // Installer Channel (For in-app updating)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, INSTALLER_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "installApk") {
                val apkPath = call.argument<String>("filePath")
                if (apkPath != null) {
                    val success = installApk(apkPath)
                    if (success) {
                        result.success(true)
                    } else {
                        result.error("INSTALL_FAILED", "Failed to launch installer intent", null)
                    }
                } else {
                    result.error("INVALID_ARGUMENT", "filePath is null", null)
                }
            } else {
                result.notImplemented()
            }
        }

        // Background & Battery Optimization Channel
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BACKGROUND_CHANNEL)
        backgroundMethodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isAccessibilityServiceEnabled" -> {
                    val expectedId = "$packageName/${ClipboardAccessibilityService::class.java.name}"
                    val enabledServices = Settings.Secure.getString(
                        contentResolver,
                        Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
                    ) ?: ""
                    val isEnabled = enabledServices.split(":").any { it.trim() == expectedId }
                    result.success(isEnabled)
                }
                "openAccessibilitySettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ACCESSIBILITY_ERROR", e.message, null)
                    }
                }
                "startBackgroundService" -> {
                    val intent = Intent(this, SyncForegroundService::class.java)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(true)
                }
                "stopBackgroundService" -> {
                    val intent = Intent(this, SyncForegroundService::class.java)
                    stopService(intent)
                    result.success(true)
                }
                "isIgnoringBatteryOptimizations" -> {
                    val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
                    val isIgnoring = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        powerManager.isIgnoringBatteryOptimizations(packageName)
                    } else {
                        true
                    }
                    result.success(isIgnoring)
                }
                "requestIgnoreBatteryOptimizations" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        try {
                            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                data = Uri.parse("package:$packageName")
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            e.printStackTrace()
                            // Fallback to opening full settings page if intent fails
                            try {
                                val intent = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                                startActivity(intent)
                                result.success(true)
                            } catch (err: Exception) {
                                result.error("BATTERY_OPTIMIZATION_ERROR", err.message, null)
                            }
                        }
                    } else {
                        result.success(true)
                    }
                }
                "scanFile" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath != null) {
                        try {
                            android.media.MediaScannerConnection.scanFile(
                                this,
                                arrayOf(filePath),
                                null
                            ) { path, uri ->
                                // Scan complete
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SCAN_ERROR", e.message, null)
                        }
                    } else {
                        result.error("INVALID_ARGUMENT", "filePath is null", null)
                    }
                }
                "openFileLocation" -> {
                    val filePath = call.argument<String>("filePath")
                    val isDirectory = call.argument<Boolean>("isDirectory") ?: false
                    if (filePath != null) {
                        try {
                            val file = File(filePath)
                            if (file.exists()) {
                                if (isDirectory || file.isDirectory) {
                                    // Open directory in native system files app
                                    val intent = Intent(Intent.ACTION_VIEW).apply {
                                        val uri = getUriForFile(file)
                                        setDataAndType(uri, "resource/folder")
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    if (intent.resolveActivity(packageManager) != null) {
                                        startActivity(intent)
                                    } else {
                                        // Fallback via primary external storage contract
                                        val selectedUri = Uri.parse("content://com.android.externalstorage.documents/document/primary:" + filePath.substringAfter("/storage/emulated/0/"))
                                        val contractIntent = Intent(Intent.ACTION_VIEW).apply {
                                            setDataAndType(selectedUri, "vnd.android.document/directory")
                                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                                        }
                                        startActivity(contractIntent)
                                    }
                                } else {
                                    // Open file in default viewer application
                                    val intent = Intent(Intent.ACTION_VIEW).apply {
                                        val uri = getUriForFile(file)
                                        val type = contentResolver.getType(uri) ?: getMimeType(file)
                                        setDataAndType(uri, type)
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(intent)
                                }
                                result.success(true)
                            } else {
                                result.error("NOT_FOUND", "File does not exist on disk", null)
                            }
                        } catch (e: Exception) {
                            result.error("OPEN_ERROR", e.message, null)
                        }
                    } else {
                        result.error("INVALID_ARGUMENT", "filePath is null", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        try {
            unregisterReceiver(otpReceiver)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun getMimeType(file: File): String {
        val extension = file.extension.lowercase()
        if (extension == "mp4" || extension == "mov" || extension == "mkv" || extension == "3gp" || extension == "avi" || extension == "webm") {
            return "video/*"
        }
        if (extension == "jpg" || extension == "jpeg" || extension == "png" || extension == "gif" || extension == "webp" || extension == "heic") {
            return "image/*"
        }
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: "*/*"
    }

    private fun installApk(filePath: String): Boolean {
        return try {
            val file = File(filePath)
            if (!file.exists()) return false

            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(getUriForFile(file), "application/vnd.android.package-archive")
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION
            }
            context.startActivity(intent)
            true
        } catch (e: Exception) {
            e.printStackTrace()
            false
        }
    }

    private fun getUriForFile(file: File): Uri {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                file
            )
        } else {
            Uri.fromFile(file)
        }
    }
}
