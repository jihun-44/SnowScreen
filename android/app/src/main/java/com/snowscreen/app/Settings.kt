package com.snowscreen.app

import android.content.Context
import android.content.SharedPreferences

class Settings(context: Context) {
    val store: SharedPreferences = context.getSharedPreferences("snow", Context.MODE_PRIVATE)

    var on: Boolean
        get() = store.getBoolean("on", true)
        set(value) = store.edit().putBoolean("on", value).apply()

    /** 0 light, 1 normal, 2 heavy. */
    var amount: Int
        get() = store.getInt("amount", 1).coerceIn(0, 2)
        set(value) = store.edit().putInt("amount", value).apply()

    var piles: Boolean
        get() = store.getBoolean("piles", true)
        set(value) = store.edit().putBoolean("piles", value).apply()
}
