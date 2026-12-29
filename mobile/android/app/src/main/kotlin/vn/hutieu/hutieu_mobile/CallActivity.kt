package vn.hutieu.hutieu_mobile

import android.app.Activity
import android.app.KeyguardManager
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.content.res.ColorStateList
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import java.lang.ref.WeakReference

/** Màn hình cuộc gọi đến khi máy đang khóa. Chỉ có tên người gọi và hai nút, không có dữ liệu của quán. */
class CallActivity : Activity() {
    private val channel get() = intent.getIntExtra("channel", 0)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        Push.callScreen = WeakReference(this)
        show()
        // Thông báo tự hết hạn sau 55 giây, màn hình này cũng vậy
        window.decorView.postDelayed({ finish() }, 55_000)
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        show()
    }

    fun closeFor(id: Int) {
        if (id == channel) finish()
    }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun show() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setBackgroundColor(Color.parseColor("#0b2345"))
            setPadding(dp(24), dp(112), dp(24), dp(72))
        }
        root.addView(text(intent.getStringExtra("title") ?: "Thảo luận", 32f, Color.WHITE))
        root.addView(text(intent.getStringExtra("body") ?: "Cuộc gọi đến", 17f, Color.parseColor("#d5deec")))
        root.addView(View(this), LinearLayout.LayoutParams(1, 0, 1f))
        val row = LinearLayout(this).apply { gravity = Gravity.CENTER }
        row.addView(button("Từ chối", "#b3261e", R.drawable.ic_tat_may) { decline() }, half())
        row.addView(button("Nghe", "#157347", R.drawable.ic_nghe_may) { answer() }, half())
        root.addView(row, LinearLayout.LayoutParams(-1, -2))
        setContentView(root)
    }

    private fun half() = LinearLayout.LayoutParams(0, -2, 1f)

    private fun text(value: String, size: Float, color: Int) = TextView(this).apply {
        text = value
        textSize = size
        setTextColor(color)
        gravity = Gravity.CENTER
        setPadding(0, dp(6), 0, dp(6))
    }

    private fun button(label: String, color: String, icon: Int, tap: () -> Unit) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER
        addView(ImageView(context).apply {
            setImageResource(icon)
            scaleType = ImageView.ScaleType.CENTER
            background = RippleDrawable(ColorStateList.valueOf(0x40ffffff), GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor(color))
            }, null)
            contentDescription = label
            setOnClickListener { tap() }
        }, LinearLayout.LayoutParams(dp(76), dp(76)))
        addView(text(label, 16f, Color.WHITE))
    }

    private fun decline() {
        Push.decline(applicationContext, channel, intent.getStringExtra("token")) {}
        finish()
    }

    /** Máy đang khóa thì phải mở khóa trước, giống bấm vào bất kỳ thông báo nào khác. */
    private fun answer() {
        val go = {
            startActivity(Push.openIntent(this, Push.ANSWER, channel, intent.getStringExtra("title"), intent.getStringExtra("token")))
            finish()
        }
        val lock = getSystemService(KeyguardManager::class.java)
        if (Build.VERSION.SDK_INT >= 26 && lock.isKeyguardLocked) {
            lock.requestDismissKeyguard(this, object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() = go()
            })
        } else {
            go()
        }
    }
}
