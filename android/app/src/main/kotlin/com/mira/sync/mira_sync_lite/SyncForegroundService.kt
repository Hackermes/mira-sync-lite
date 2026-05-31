package com.mira.sync.mira_sync_lite

import android.app.PendingIntent
import android.content.ClipboardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.PrintWriter
import java.net.ServerSocket
import java.net.Socket
import org.json.JSONArray
import java.io.File

class SyncForegroundService : Service() {
    companion object {
        const val ACTION_SYNC_CLIPBOARD = "com.mira.sync.ACTION_SYNC_CLIPBOARD"

        fun broadcastClipboard(context: Context, text: String) {
            Thread {
                try {
                    val ips = getPairedDevicesIps(context)
                    for (ip in ips) {
                        Thread {
                            try {
                                val socket = Socket(ip, 10219)
                                val writer = PrintWriter(socket.getOutputStream(), true)
                                writer.print(text)
                                writer.flush()
                                socket.close()
                            } catch (e: Exception) {
                                e.printStackTrace()
                            }
                        }.start()
                    }
                } catch (e: Exception) {
                    e.printStackTrace()
                }
            }.start()
        }

        private fun getPairedDevicesIps(context: Context): List<String> {
            val ips = mutableListOf<String>()
            try {
                val file = File(context.filesDir.parentFile, "app_flutter/paired_devices.json")
                if (file.exists()) {
                    val content = file.readText()
                    val jsonArray = JSONArray(content)
                    for (i in 0 until jsonArray.length()) {
                        val obj = jsonArray.getJSONObject(i)
                        val ip = obj.optString("lastKnownIp")
                        if (ip != null && ip.isNotEmpty()) {
                            ips.add(ip)
                        }
                    }
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
            return ips
        }
    }

    private val CHANNEL_ID = "mira_sync_lite_background_channel"
    private val NOTIFICATION_ID = 8812
    
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    private var tcpServer: ServerSocket? = null
    private var isTcpRunning = false

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        startTcpListener()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_SYNC_CLIPBOARD) {
            syncClipboardNatively()
        }

        val notification = buildNotification()
        startForeground(NOTIFICATION_ID, notification)
        
        acquireLocks()
        
        return START_STICKY
    }

    private fun startTcpListener() {
        isTcpRunning = true
        Thread {
            try {
                tcpServer = ServerSocket(10219)
                while (isTcpRunning) {
                    val socket = tcpServer?.accept() ?: break
                    Thread {
                        handleIncomingTcpConnection(socket)
                    }.start()
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }.start()
    }

    private fun handleIncomingTcpConnection(socket: Socket) {
        try {
            val reader = BufferedReader(InputStreamReader(socket.getInputStream()))
            val payload = reader.readText().trim()
            socket.close()

            if (payload.isNotEmpty()) {
                val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                val clipData = android.content.ClipData.newPlainText("Mira Sync Clipboard", payload)
                clipboard.setPrimaryClip(clipData)

                val localIntent = Intent("com.mira.sync.CLIPBOARD_SYNCED").apply {
                    putExtra("text", payload)
                }
                sendBroadcast(localIntent)
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun stopTcpListener() {
        isTcpRunning = false
        try {
            tcpServer?.close()
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun syncClipboardNatively() {
        try {
            val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            if (clipboard.hasPrimaryClip()) {
                val clipData = clipboard.primaryClip
                if (clipData != null && clipData.itemCount > 0) {
                    val text = clipData.getItemAt(0).text?.toString()
                    if (text != null && text.isNotEmpty()) {
                        val localIntent = Intent("com.mira.sync.CLIPBOARD_SYNCED").apply {
                            putExtra("text", text)
                        }
                        sendBroadcast(localIntent)
                        broadcastClipboard(this, text)
                    }
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun acquireLocks() {
        if (wakeLock == null) {
            val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "MiraSyncLite::BackgroundWakeLock")
            wakeLock?.acquire()
        }
        
        if (wifiLock == null) {
            val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            wifiLock = wifiManager.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "MiraSyncLite::BackgroundWifiLock")
            wifiLock?.acquire()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        stopTcpListener()
        wakeLock?.let {
            if (it.isHeld) it.release()
        }
        wifiLock?.let {
            if (it.isHeld) it.release()
        }
    }

    override fun onBind(intent: Intent?): IBinder? {
        return null
    }

    private fun buildNotification(): Notification {
        val syncIntent = Intent(this, ClipboardSyncActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
        }
        val syncPendingIntent = PendingIntent.getActivity(
            this,
            2,
            syncIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Mira Sync")
            .setContentText("Mira Sync keeping background sync active")
            .setSmallIcon(android.R.drawable.ic_menu_share)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setOngoing(true)
            .addAction(android.R.drawable.ic_menu_share, "Sync Clipboard", syncPendingIntent)
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val name = "Mira Sync Background Channel"
            val descriptionText = "Keeps P2P connections alive in the background"
            val importance = NotificationManager.IMPORTANCE_LOW
            val channel = NotificationChannel(CHANNEL_ID, name, importance).apply {
                description = descriptionText
            }
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.createNotificationChannel(channel)
        }
    }
}
