package com.snowscreen.app

import android.accessibilityservice.AccessibilityService
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.view.Choreographer
import android.view.WindowInsets
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityWindowInfo

/**
 * Draws the snow in an accessibility overlay (touches pass through it) and follows the other windows.
 * Only window bounds, stacking order and each window's package name are used:
 * on-screen text and content are never read.
 */
class SnowService : AccessibilityService(), Choreographer.FrameCallback {
    companion object {
        @Volatile var instance: SnowService? = null
    }

    private lateinit var settings: Settings
    private lateinit var windowManager: WindowManager
    private val handler = Handler(Looper.getMainLooper())
    private var view: SnowView? = null
    private var world = 0L
    private var lastFrame = 0L
    private var resting = false
    private var scheduled = false
    private val packages = HashMap<Int, String>()   // window id -> app, learned from window events
    private var launcher: String? = null
    private var width = 0f
    private var height = 0f
    private var topInset = 0f
    private var bottomInset = 0f

    private val power = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = refresh()
    }
    private val changed = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        when (key) {
            "on" -> refresh()
            "amount" -> if (world != 0L) Native.setAmount(world, settings.amount)
            "piles" -> if (world != 0L) Native.setPiles(world, settings.piles)
        }
    }
    private val wake = Runnable { schedule() }

    override fun onServiceConnected() {
        settings = Settings(this)
        windowManager = getSystemService(WindowManager::class.java)
        registerReceiver(power, IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
        })
        settings.store.registerOnSharedPreferenceChangeListener(changed)
        instance = this
        refresh()
    }

    override fun onDestroy() {
        if (instance === this) {
            instance = null
            unregisterReceiver(power)
            settings.store.unregisterOnSharedPreferenceChangeListener(changed)
            stop()
        }
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED && event.windowId >= 0) {
            event.packageName?.let { packages[event.windowId] = it.toString() }
        }
        if (world != 0L) {
            Native.windowsChanged(world)
            if (resting) schedule()
        }
    }

    override fun onInterrupt() {}

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (world != 0L) {   // rotated or resized: start over at the new size
            stop()
            refresh()
        }
    }

    fun blow() {
        if (world != 0L) Native.blow(world)
    }

    /** Starts, stops or pauses according to the settings and the device's power state. */
    private fun refresh() {
        val manager = getSystemService(PowerManager::class.java)
        if (!settings.on) {
            stop()
            return
        }
        if (!manager.isInteractive || manager.isPowerSaveMode) {
            pause()
            return
        }
        // only the default home: other apps that can act as home (Settings has a fallback one) are apps
        launcher = packageManager.resolveActivity(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), PackageManager.MATCH_DEFAULT_ONLY,
        )?.activityInfo?.packageName
        if (world == 0L) start() else Native.settle(world)
        schedule()
    }

    private fun start() {
        val metrics = windowManager.currentWindowMetrics
        val density = resources.displayMetrics.density
        val bars = metrics.windowInsets.getInsetsIgnoringVisibility(WindowInsets.Type.systemBars())
        width = metrics.bounds.width() / density
        height = metrics.bounds.height() / density
        topInset = bars.top / density
        bottomInset = bars.bottom / density
        val added = SnowView(this)
        val params = WindowManager.LayoutParams(
            metrics.bounds.width(), metrics.bounds.height(),
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or
                WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED,
            PixelFormat.TRANSLUCENT,
        )
        params.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
        params.fitInsetsTypes = 0
        windowManager.addView(added, params)
        view = added
        world = Native.create(width, height, topInset, System.nanoTime(), settings.amount)
        Native.setPiles(world, settings.piles)
        lastFrame = 0
        resting = false
    }

    private fun stop() {
        pause()
        view?.let { windowManager.removeView(it) }
        view = null
        if (world != 0L) Native.destroy(world)
        world = 0
    }

    private fun pause() {
        handler.removeCallbacks(wake)
        Choreographer.getInstance().removeFrameCallback(this)
        scheduled = false
        view?.frame = null
        lastFrame = 0
    }

    /** Asks for the next frame after `delayMillis`, so the CPU sleeps through the vsyncs in between. */
    private fun schedule(delayMillis: Long = 0) {
        handler.removeCallbacks(wake)
        if (!scheduled && world != 0L) {
            scheduled = true
            Choreographer.getInstance().postFrameCallbackDelayed(this, delayMillis)
        }
    }

    /** Windows open before the service started sent no event: ask the root node for its package, nothing else. */
    private fun packageOf(window: AccessibilityWindowInfo): String? =
        packages[window.id] ?: window.root?.packageName?.toString()?.also { packages[window.id] = it }

    /** Application windows back to front, without the home screen: that is open desktop. */
    private fun appWindows(): Pair<LongArray, FloatArray> {
        val density = resources.displayMetrics.density
        val bounds = Rect()
        val found = windows
            .filter { it.type == AccessibilityWindowInfo.TYPE_APPLICATION && packageOf(it) != launcher }
            .sortedBy { it.layer }
        val ids = LongArray(found.size)
        val frames = FloatArray(found.size * 4)
        found.forEachIndexed { i, window ->
            window.getBoundsInScreen(bounds)
            ids[i] = window.id.toLong()
            frames[i * 4] = bounds.left / density
            frames[i * 4 + 1] = bounds.top / density
            frames[i * 4 + 2] = bounds.width() / density
            frames[i * 4 + 3] = bounds.height() / density
        }
        return ids to frames
    }

    override fun doFrame(frameTimeNanos: Long) {
        scheduled = false
        val handle = world
        val surface = view ?: return
        if (handle == 0L) return
        val now = frameTimeNanos / 1e9
        val elapsed = if (lastFrame == 0L) 1.0 / 60 else (frameTimeNanos - lastFrame) / 1e9
        lastFrame = frameTimeNanos
        if (Native.shouldRead(handle, now)) {
            val (ids, frames) = appWindows()
            if (Native.nothingToSee(ids, frames, width, height, topInset, bottomInset)) {
                if (!resting) surface.frame = null
                resting = true
            } else {
                if (resting || elapsed > 0.5) Native.settle(handle)
                resting = false
                Native.sync(handle, ids, frames, now)
            }
        }
        if (resting) {
            handler.postDelayed(wake, 1000)   // nothing to see; window events wake it sooner
            return
        }
        Native.step(handle, elapsed.coerceIn(0.001, 0.05).toFloat())
        surface.frame = Native.draw(handle)
        // battery first: 20 frames a second for drifting snow, 60 while a window moves (less one vsync of slack)
        schedule(if (Native.isQuick(handle, now)) 8 else 42)
    }
}
