package com.mira.sync.mira_sync_lite

import android.os.Build
import android.service.quicksettings.TileService
import android.content.Intent

class ClipboardSyncTileService : TileService() {
    override fun onClick() {
        super.onClick()
        try {
            val intent = Intent(this, ClipboardSyncActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startActivityAndCollapse(intent)
            } else {
                @Suppress("DEPRECATION")
                startActivityAndCollapse(intent)
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }
}
