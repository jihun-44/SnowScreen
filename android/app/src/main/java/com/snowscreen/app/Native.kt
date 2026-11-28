package com.snowscreen.app

/** The shared C++ snow simulation (core/src). Frames are x, y, width, height in dp, four per window. */
object Native {
    init { System.loadLibrary("snow") }

    external fun create(width: Float, height: Float, topInset: Float, seed: Long, amount: Int): Long
    external fun destroy(handle: Long)
    external fun step(handle: Long, dt: Float)
    external fun blow(handle: Long)
    external fun settle(handle: Long)
    external fun setAmount(handle: Long, amount: Int)
    external fun setPiles(handle: Long, on: Boolean)
    external fun windowsChanged(handle: Long)
    external fun shouldRead(handle: Long, now: Double): Boolean
    external fun isQuick(handle: Long, now: Double): Boolean
    external fun sync(handle: Long, ids: LongArray, frames: FloatArray, now: Double)
    external fun nothingToSee(ids: LongArray, frames: FloatArray, width: Float, height: Float, top: Float, bottom: Float): Boolean
    external fun draw(handle: Long): FloatArray
    external fun sprite(kind: Int): ByteArray
}
