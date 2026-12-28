package vn.hutieu.hutieu_mobile

import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var ring: MediaPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
        stopRing()
        super.onStop()
    }
}
