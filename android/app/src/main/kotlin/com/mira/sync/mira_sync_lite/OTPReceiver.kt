package com.mira.sync.mira_sync_lite

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.telephony.SmsMessage
import androidx.core.app.NotificationCompat
import java.util.regex.Pattern

class OTPReceiver : BroadcastReceiver() {
    private val NOTIFICATION_ID = 8813
    private val CHANNEL_ID = "mira_sync_otp_channel"

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == "android.provider.Telephony.SMS_RECEIVED") {
            val bundle = intent.extras ?: return
            try {
                val pdus = bundle.get("pdus") as Array<*>? ?: return
                for (pdu in pdus) {
                    val format = bundle.getString("format")
                    val message = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        SmsMessage.createFromPdu(pdu as ByteArray, format)
                    } else {
                        @Suppress("DEPRECATION")
                        SmsMessage.createFromPdu(pdu as ByteArray)
                    } ?: continue

                    val body = message.messageBody ?: continue
                    val otp = extractOTP(body)
                    if (otp != null) {
                        // 1. Copy to local Android Clipboard
                        copyToClipboard(context, otp)

                        // 2. Broadcast to MainActivity (which will notify Dart)
                        val localIntent = Intent("com.mira.sync.OTP_RECEIVED").apply {
                            putExtra("otp", otp)
                        }
                        context.sendBroadcast(localIntent)

                        // 3. Show high-priority system Notification
                        showOTPNotification(context, otp)
                        break
                    }
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    private fun extractOTP(body: String): String? {
        val lowerBody = body.lowercase()
        // Keywords that represent verification codes/OTPs
        val containsKeyword = lowerBody.contains("otp") || 
                              lowerBody.contains("code") || 
                              lowerBody.contains("verification") || 
                              lowerBody.contains("verif") || 
                              lowerBody.contains("activation") || 
                              lowerBody.contains("one-time")

        if (!containsKeyword) return null

        // Pattern for 4 to 8 digit numbers
        val pattern = Pattern.compile("\\b\\d{4,8}\\b")
        val matcher = pattern.matcher(body)
        if (matcher.find()) {
            return matcher.group()
        }
        return null
    }

    private fun copyToClipboard(context: Context, text: String) {
        val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = ClipData.newPlainText("Mira Sync OTP", text)
        clipboard.setPrimaryClip(clip)
    }

    private fun showOTPNotification(context: Context, otp: String) {
        val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Mira Sync OTP Sync",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Notifies when OTP is auto-copied and synced"
            }
            notificationManager.createNotificationChannel(channel)
        }

        // Action intent to open MainActivity
        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val pendingIntent = PendingIntent.getActivity(
            context,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        )

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setContentTitle("Mira Sync")
            .setContentText("OTP code $otp copied and synced to MacBook!")
            .setSmallIcon(android.R.drawable.ic_menu_share)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setContentIntent(pendingIntent)
            .setAutoCancel(true)
            .build()

        notificationManager.notify(NOTIFICATION_ID, notification)
    }
}
