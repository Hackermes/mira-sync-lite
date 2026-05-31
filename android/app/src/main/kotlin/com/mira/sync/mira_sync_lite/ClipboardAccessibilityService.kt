package com.mira.sync.mira_sync_lite

import android.accessibilityservice.AccessibilityService
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.view.accessibility.AccessibilityEvent

class ClipboardAccessibilityService : AccessibilityService() {

    private var lastText: String = ""
    private var clipboardManager: ClipboardManager? = null

    private val clipListener = ClipboardManager.OnPrimaryClipChangedListener {
        checkClipboard()
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        clipboardManager = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        clipboardManager?.addPrimaryClipChangedListener(clipListener)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // Fallback check on standard accessibility interaction events to ensure no change is skipped
        checkClipboard()
    }

    private fun checkClipboard() {
        try {
            val clipboard = clipboardManager ?: getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            if (clipboard.hasPrimaryClip()) {
                val clipData = clipboard.primaryClip
                if (clipData != null && clipData.itemCount > 0) {
                    val text = clipData.getItemAt(0).text?.toString()
                    if (text != null && text.isNotEmpty() && text != lastText) {
                        lastText = text
                        // Broadcast local intent to MainActivity to trigger background/connected sync
                        val localIntent = Intent("com.mira.sync.CLIPBOARD_SYNCED").apply {
                            putExtra("text", text)
                        }
                        sendBroadcast(localIntent)
                        
                        // Broadcast raw TCP clipboard natively in the background to all connected peers
                        SyncForegroundService.broadcastClipboard(this, text)
                    }
                }
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    override fun onInterrupt() {
        // Required callback method
    }

    override fun onDestroy() {
        super.onDestroy()
        try {
            clipboardManager?.removePrimaryClipChangedListener(clipListener)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }
}
