package vn.hutieu.hutieu_mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Chỉ có trong bản debug: thử thông báo bằng adb khi chưa có dự án Firebase.
 *  adb shell am broadcast -n vn.hutieu.hutieu_mobile/.PushTestReceiver --es type message --es channel 7 --es title An --es body "Đã gửi" */
class PushTestReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val data = intent.extras?.keySet().orEmpty().associateWith { intent.getStringExtra(it).orEmpty() }
        Push.handle(context.applicationContext, data)
    }
}
