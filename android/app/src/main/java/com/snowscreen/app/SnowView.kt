package com.snowscreen.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.view.View

/** Draws the packed list from [Native.draw]. Falling snow never shows over a window. */
class SnowView(context: Context) : View(context) {
    var frame: FloatArray? = null
        set(value) {
            field = value
            invalidate()
        }

    private val density = resources.displayMetrics.density
    private val flake = Paint(Paint.FILTER_BITMAP_FLAG)
    private val gradient = LinearGradient(0f, 0f, 0f, 1f, -0x1, -0x302310, Shader.TileMode.CLAMP)
    private val snow = Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = gradient }
    private val matrix = Matrix()
    private val path = Path()

    // 16 px copies of the four shapes, so tiny flakes don't shimmer
    private val shapes = Array(4) { kind ->
        val rgba = Native.sprite(kind)
        val pixels = IntArray(64 * 64) { i -> ((rgba[i * 4 + 3].toInt() and 0xff) shl 24) or 0xffffff }
        val big = Bitmap.createBitmap(pixels, 64, 64, Bitmap.Config.ARGB_8888)
        Bitmap.createScaledBitmap(Bitmap.createScaledBitmap(big, 32, 32, true), 16, 16, true)
    }

    override fun onDraw(canvas: Canvas) {
        val data = frame ?: return
        canvas.scale(density, density)
        var at = 0
        val behindCount = data[at].toInt()
        val behindStart = at + 1
        at = behindStart + behindCount * 6
        val windows = data[at++].toInt()
        val starts = IntArray(windows)
        for (i in 0 until windows) {
            starts[i] = at
            at += 6 + data[at + 5].toInt() * 2
            at += 1 + data[at].toInt() * 6
        }

        // falling snow passes behind every window
        canvas.save()
        for (start in starts) clipOut(canvas, data, start)
        sprites(canvas, data, behindStart, behindCount)
        canvas.restore()

        // back to front: each window's snow shows only where no window is in front of it
        for (i in 0 until windows) {
            canvas.save()
            for (j in i + 1 until windows) clipOut(canvas, data, starts[j])
            val start = starts[i]
            val top = data[start + 1]
            val crest = data[start + 4]
            val points = data[start + 5].toInt()
            var p = start + 6
            if (points > 2) {
                path.rewind()
                path.moveTo(data[p], data[p + 1])
                for (k in 1 until points) path.lineTo(data[p + k * 2], data[p + k * 2 + 1])
                path.close()
                matrix.setScale(1f, maxOf(top - crest, 1f))
                matrix.postTranslate(0f, crest)
                gradient.setLocalMatrix(matrix)
                snow.shader = gradient
                canvas.drawPath(path, snow)
            }
            p += points * 2
            sprites(canvas, data, p + 1, data[p].toInt())
            canvas.restore()
        }
    }

    private fun clipOut(canvas: Canvas, data: FloatArray, start: Int) {
        canvas.clipOutRect(data[start], data[start + 1], data[start] + data[start + 2], data[start + 1] + data[start + 3])
    }

    private fun sprites(canvas: Canvas, data: FloatArray, start: Int, count: Int) {
        for (i in 0 until count) {
            val s = start + i * 6
            val size = data[s + 2]
            matrix.setScale(size / 16f, size / 16f)
            matrix.postTranslate(-size / 2, -size / 2)
            if (data[s + 3] != 0f) matrix.postRotate(Math.toDegrees(data[s + 3].toDouble()).toFloat())
            matrix.postTranslate(data[s], data[s + 1])
            flake.alpha = (data[s + 4] * 255).toInt().coerceIn(0, 255)
            canvas.drawBitmap(shapes[data[s + 5].toInt()], matrix, flake)
        }
    }
}
