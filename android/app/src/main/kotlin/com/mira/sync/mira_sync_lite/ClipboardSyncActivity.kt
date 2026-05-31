package com.mira.sync.mira_sync_lite

import android.app.Activity
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.Toast

class ClipboardSyncActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        syncClipboardAndFinish()
    }

    private fun syncClipboardAndFinish() {
        try {
            val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            if (clipboard.hasPrimaryClip()) {
                val clipData = clipboard.primaryClip
                if (clipData != null && clipData.itemCount > 0) {
                    val text = clipData.getItemAt(0).text?.toString()
                    if (text != null && text.isNotEmpty()) {
                        // Broadcast local intent so Dart UI gets it if open
                        val localIntent = Intent("com.mira.sync.CLIPBOARD_SYNCED").apply {
                            putExtra("text", text)
                        }
                        sendBroadcast(localIntent)
                        
                        // Broadcast raw TCP clipboard natively in the background to all connected peers
                        SyncForegroundService.broadcastClipboard(this, text)
                        
                        Toast.makeText(this, "Clipboard Synced to Connected Devices!", Toast.LENGTH_SHORT).show()
                    }
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
        finish()
    }
}
