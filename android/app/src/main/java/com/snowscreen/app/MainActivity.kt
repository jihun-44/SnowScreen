package com.snowscreen.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings as SystemSettings
import android.view.ViewGroup.LayoutParams
import android.widget.Button
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView

class MainActivity : Activity() {
    private lateinit var status: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val settings = Settings(this)
        val pad = (24 * resources.displayMetrics.density).toInt()
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
        }
        fun <T : android.view.View> add(view: T): T {
            column.addView(view, LinearLayout.LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
                bottomMargin = pad / 2
            })
            return view
        }
        fun text(value: String, size: Float = 16f) = add(TextView(this).apply { text = value; textSize = size })

        text("눈 오는 화면", 24f)
        status = text("")
        text(getString(R.string.disclosure), 14f)
        add(Button(this).apply {
            text = "접근성 설정 열기"
            setOnClickListener { startActivity(Intent(SystemSettings.ACTION_ACCESSIBILITY_SETTINGS)) }
        })
        text("스위치가 회색이라 켤 수 없으면: 앱 정보를 열고 오른쪽 위 ⋮ > 제한된 설정 허용을 누른 뒤 다시 켜 주세요.", 14f)
        add(Button(this).apply {
            text = "앱 정보 열기"
            setOnClickListener {
                startActivity(Intent(SystemSettings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", packageName, null)))
            }
        })
        add(Switch(this).apply {
            text = "눈 켜기"
            isChecked = settings.on
            setOnCheckedChangeListener { _, value -> settings.on = value }
        })
        add(Button(this).apply {
            text = "눈 날리기"
            setOnClickListener { SnowService.instance?.blow() }
        })
        text("눈 양")
        add(RadioGroup(this).apply {
            orientation = RadioGroup.HORIZONTAL
            listOf("적게", "보통", "많이").forEachIndexed { i, label ->
                addView(RadioButton(this@MainActivity).apply { id = i + 1; text = label })
            }
            check(settings.amount + 1)
            setOnCheckedChangeListener { _, checked -> settings.amount = checked - 1 }
        })
        add(Switch(this).apply {
            text = "창에 눈 쌓기"
            isChecked = settings.piles
            setOnCheckedChangeListener { _, value -> settings.piles = value }
        })
        text("앱 창 위의 눈은 팝업 창, 분할 화면, DeX에서 보여요. 앱이 전체 화면이면 눈이 쉬어요.", 14f)
        setContentView(ScrollView(this).apply {
            fitsSystemWindows = true
            addView(column)
        })
    }

    override fun onResume() {
        super.onResume()
        status.text = if (SnowService.instance != null) "접근성 서비스가 켜져 있어요."
        else "아래에서 접근성 설정을 열고 '눈 오는 화면'을 켜 주세요."
    }
}
