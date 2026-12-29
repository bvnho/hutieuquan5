package vn.hutieu.hutieu_mobile

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import androidx.core.content.ContextCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import java.lang.ref.WeakReference
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread
import org.json.JSONObject

/** Thông báo tin nhắn và cuộc gọi. Chạy được cả khi app đã tắt nên không dùng tới Flutter. */
object Push {
    const val OPEN = "vn.hutieu.OPEN_CHAT"
    const val ANSWER = "vn.hutieu.ANSWER_CALL"
    private const val MESSAGES = "tin_nhan"
    private const val CALLS = "cuoc_goi"
    private const val RING_MS = 55_000L

    /** Màn hình Flutter đang nghe sự kiện (đã đăng nhập). Sự kiện đến sớm hơn thì chờ ở [pending]. */
    private var listener: ((Map<String, Any?>) -> Unit)? = null
    private val pending = mutableListOf<Map<String, Any?>>()
    private val main = Handler(Looper.getMainLooper())
    var visible = false
    var callScreen: WeakReference<CallActivity>? = null

    private fun prefs(c: Context) = c.getSharedPreferences("hutieu_push", Context.MODE_PRIVATE)

    fun listen(onEvent: ((Map<String, Any?>) -> Unit)?) {
        listener = onEvent
        if (onEvent != null) {
            pending.forEach(onEvent)
            pending.clear()
        }
    }

    private fun emit(event: Map<String, Any?>) = main.post {
        val send = listener
        if (send != null) send(event) else {
            pending.clear() // chỉ việc bấm gần nhất còn ý nghĩa
            pending.add(event)
        }
    }

    // ------------------------------------------------------------ bật, tắt
    fun start(c: Context, args: Map<String, Any?>, done: (String?) -> Unit) {
        val fb = args["android"] as? Map<*, *> ?: return done(null)
        prefs(c).edit().putString("server", args["server"] as String).putString("db", args["db"] as String)
            .putBoolean("on", true).apply()
        try {
            val options = FirebaseOptions.Builder().setProjectId(fb["project"] as String)
                .setGcmSenderId(fb["sender"] as String).setApplicationId(fb["app"] as String)
                .setApiKey(fb["key"] as String).build()
            val old = FirebaseApp.getApps(c).firstOrNull()
            if (old != null && old.options != options) old.delete()
            if (FirebaseApp.getApps(c).isEmpty()) FirebaseApp.initializeApp(c, options)
            FirebaseMessaging.getInstance().token.addOnCompleteListener { done(if (it.isSuccessful) it.result else null) }
        } catch (_: Exception) {
            done(null) // máy không có dịch vụ Google: app vẫn dùng bình thường, chỉ không có thông báo
        }
    }

    fun stop(c: Context) {
        prefs(c).edit().clear().apply()
        NotificationManagerCompat.from(c).cancelAll()
        pending.clear()
        if (FirebaseApp.getApps(c).isNotEmpty()) FirebaseMessaging.getInstance().deleteToken()
    }

    // ------------------------------------------------------------ nhận
    fun handle(c: Context, data: Map<String, String>) {
        if (!prefs(c).getBoolean("on", false)) return
        val channel = data["channel"]?.toIntOrNull() ?: return
        val using = visible && listener != null
        when (data["type"]) {
            "message" -> if (using) emit(event("message", channel, data)) else showMessage(c, channel, data)
            // app đang mở thì tự đổ chuông trong app
            "call" -> if (using) emit(event("call", channel, data)) else showCall(c, channel, data)
            "cancel" -> endCall(c, channel)
            "missed" -> {
                endCall(c, channel)
                showMessage(c, channel, data)
            }
        }
    }

    private fun event(action: String, channel: Int, data: Map<String, String?>) =
        mapOf("action" to action, "channel" to channel, "title" to data["title"], "body" to data["body"])

    private fun open(c: Context, action: String, channel: Int, data: Map<String, String>) = PendingIntent.getActivity(
        c, channel, openIntent(c, action, channel, data["title"], data["token"]),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    fun openIntent(c: Context, action: String, channel: Int, title: String?, token: String?): Intent =
        Intent(c, MainActivity::class.java).setAction(action)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("channel", channel).putExtra("title", title).putExtra("token", token)

    private fun base(c: Context, id: String, data: Map<String, String>) = NotificationCompat.Builder(c, id)
        .setSmallIcon(R.drawable.ic_thong_bao).setColor(0xff1253cc.toInt())
        .setContentTitle(data["title"]).setContentText(data["body"]).setAutoCancel(true)

    private fun post(c: Context, tag: String, channel: Int, n: Notification) {
        if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(c, Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED) return
        NotificationManagerCompat.from(c).notify(tag, channel, n)
    }

    private fun showMessage(c: Context, channel: Int, data: Map<String, String>) {
        channels(c)
        post(c, "msg", channel, base(c, MESSAGES, data).setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(NotificationCompat.PRIORITY_HIGH).setDefaults(NotificationCompat.DEFAULT_ALL)
            .setContentIntent(open(c, OPEN, channel, data)).build())
    }

    private fun showCall(c: Context, channel: Int, data: Map<String, String>) {
        channels(c)
        // Chỉ thông báo vừa nhận mới mở được cuộc gọi: app khác không giả nút Nghe để bật micrô.
        prefs(c).edit().putString("call", data["token"]).apply()
        val screen = PendingIntent.getActivity(
            c, channel, Intent(c, CallActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra("channel", channel).putExtra("title", data["title"]).putExtra("body", data["body"])
                .putExtra("token", data["token"]),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val decline = PendingIntent.getBroadcast(
            c, channel, Intent(c, DeclineReceiver::class.java).putExtra("channel", channel).putExtra("token", data["token"]),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val caller = Person.Builder().setName(data["title"]).setImportant(true).build()
        val n = base(c, CALLS, data).setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX).setOngoing(true).setTimeoutAfter(RING_MS)
            .setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE))
            .setStyle(NotificationCompat.CallStyle.forIncomingCall(caller, decline, open(c, ANSWER, channel, data)))
            .setFullScreenIntent(screen, true).setContentIntent(open(c, OPEN, channel, data)).build()
        n.flags = n.flags or Notification.FLAG_INSISTENT // chuông lặp lại tới khi nghe hoặc tắt
        post(c, "call", channel, n)
    }

    private fun channels(c: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val m = c.getSystemService(NotificationManager::class.java)
        m.createNotificationChannel(NotificationChannel(MESSAGES, "Tin nhắn", NotificationManager.IMPORTANCE_HIGH))
        m.createNotificationChannel(NotificationChannel(CALLS, "Cuộc gọi đến", NotificationManager.IMPORTANCE_HIGH).apply {
            setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE), AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 800, 800)
        })
    }

    // ------------------------------------------------------------ bấm
    fun clearChat(c: Context, channel: Int) = NotificationManagerCompat.from(c).cancel("msg", channel)

    fun endCall(c: Context, channel: Int) {
        NotificationManagerCompat.from(c).cancel("call", channel)
        main.post { callScreen?.get()?.closeFor(channel) }
    }

    /** Người dùng bấm vào thông báo. Bỏ qua khi mở lại app từ danh sách gần đây. */
    fun opened(c: Context, intent: Intent?) {
        val action = intent?.action
        if (action != OPEN && action != ANSWER) return
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val channel = intent.getIntExtra("channel", 0)
        intent.action = Intent.ACTION_MAIN
        endCall(c, channel)
        clearChat(c, channel)
        val token = prefs(c).getString("call", null)
        val answer = action == ANSWER && token != null && token == intent.getStringExtra("token")
        if (answer) prefs(c).edit().remove("call").apply()
        emit(mapOf("action" to if (answer) "answer" else "open", "channel" to channel,
            "title" to intent.getStringExtra("title")))
    }

    fun decline(c: Context, channel: Int, token: String?, done: () -> Unit) {
        endCall(c, channel)
        val server = prefs(c).getString("server", null)
        val db = prefs(c).getString("db", null)
        if (server == null || token == null) return done()
        thread {
            try {
                val http = URL(server.trimEnd('/') + "/hutieu_mobile/call/decline").openConnection() as HttpURLConnection
                http.connectTimeout = 6000
                http.readTimeout = 6000
                http.requestMethod = "POST"
                http.doOutput = true
                http.setRequestProperty("Content-Type", "application/json")
                http.setRequestProperty("X-Odoo-Database", db)
                http.outputStream.use {
                    it.write(JSONObject(mapOf("jsonrpc" to "2.0", "params" to mapOf("token" to token)))
                        .toString().toByteArray())
                }
                http.responseCode
                http.disconnect()
            } catch (_: Exception) {
                // mất mạng: bên gọi tự hết chuông sau 55 giây
            } finally {
                done()
            }
        }
    }
}

class PushService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) = Push.handle(applicationContext, message.data)
}

class DeclineReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val wait = goAsync()
        Push.decline(context.applicationContext, intent.getIntExtra("channel", 0), intent.getStringExtra("token")) {
            wait.finish()
        }
    }
}
