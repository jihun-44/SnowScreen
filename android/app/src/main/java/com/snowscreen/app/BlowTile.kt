package com.snowscreen.app

import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/** A quick settings button that blows the snow away. */
class BlowTile : TileService() {
    override fun onStartListening() {
        qsTile?.apply {
            state = if (SnowService.instance != null) Tile.STATE_ACTIVE else Tile.STATE_UNAVAILABLE
            updateTile()
        }
    }

    override fun onClick() {
        SnowService.instance?.blow()
    }
}
