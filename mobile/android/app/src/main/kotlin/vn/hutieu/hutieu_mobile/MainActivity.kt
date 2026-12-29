package vn.hutieu.hutieu_mobile

import android.Manifest
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var ring: MediaPlayer? = null
    private var askedNotify: (() -> Unit)? = null
    private val askNotify = registerForActivityResult(ActivityResultContracts.RequestPermission()) {
        askedNotify?.invoke()
        askedNotify = null
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) Push.opened(this, intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        Push.opened(this, intent)
    }

    override fun onStart() {
        super.onStart()
        Push.visible = true
    }

    override fun onDestroy() {
        Push.listen(null)
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val push = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hutieu/push")
        push.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val begin = {
                        Push.start(applicationContext, call.arguments()!!) { token ->
                            result.success(token?.let { mapOf("platform" to "android", "token" to it) })
                        }
                    }
                    if (Build.VERSION.SDK_INT >= 33 && askedNotify == null) {
                        askedNotify = begin // từ chối vẫn đăng ký: app đang mở vẫn báo, bật lại trong Cài đặt là chạy
                        askNotify.launch(Manifest.permission.POST_NOTIFICATIONS)
                    } else {
                        begin()
                    }
                }
                "listen" -> {
                    Push.listen { push.invokeMethod("event", it) }
                    result.success(null)
                }
                "pause" -> {
                    Push.listen(null)
                    result.success(null)
                }
                "stop" -> {
                    Push.stop(applicationContext)
                    result.success(null)
                }
                "clear" -> {
                    Push.clearChat(applicationContext, call.arguments()!!)
                    result.success(null)
                }
                "callEnded" -> {
                    Push.endCall(applicationContext, call.arguments()!!)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hutieu/discuss_ringtone")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        stopRing()
                        try {
                            val uri = RingtoneManager.getActualDefaultRingtoneUri(
                                this, RingtoneManager.TYPE_RINGTONE
                            )
                            if (uri != null) {
                                val player = MediaPlayer()
                                ring = player
                                player.setAudioAttributes(
                                    AudioAttributes.Builder()
                                        .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                        .build()
                                )
                                player.setDataSource(this, uri)
                                player.isLooping = true
                                player.prepare()
                                player.start()
                            }
                            result.success(null)
                        } catch (error: Exception) {
                            stopRing()
                            result.error("ringtone", error.localizedMessage, null)
                        }
                    }
                    "stop" -> {
                        stopRing()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun stopRing() {
        ring?.release()
        ring = null
    }

    override fun onStop() {
        Push.visible = false
        stopRing()
        super.onStop()
    }
}
