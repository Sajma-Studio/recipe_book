package ua.kuhar.recipe_book

import android.content.Intent
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var ready = false
    private fun yt(): YoutubeDL {
        val y = YoutubeDL.getInstance()
        if (!ready) { y.init(applicationContext); ready = true }
        return y
    }

    override fun onNewIntent(i: Intent) { super.onNewIntent(i); setIntent(i) }

    override fun configureFlutterEngine(e: FlutterEngine) {
        super.configureFlutterEngine(e)
        MethodChannel(e.dartExecutor.binaryMessenger, "ytdlp").setMethodCallHandler { call, res ->
            if (call.method == "shared") {
                val t = if (intent?.action == Intent.ACTION_SEND) intent.getStringExtra(Intent.EXTRA_TEXT) else null
                intent?.action = null
                res.success(t)
                return@setMethodCallHandler
            }
            Thread {
                try {
                    val out: Any? = when (call.method) {
                        "info" -> {
                            val i = yt().getInfo(call.argument<String>("url")!!)
                            mapOf("title" to i.title, "description" to i.description, "thumbnail" to i.thumbnail, "duration" to i.duration)
                        }
                        "download" -> {
                            val r = YoutubeDLRequest(call.argument<String>("url")!!)
                            r.addOption("--no-playlist")
                            r.addOption("-f", "best[ext=mp4]/best")
                            r.addOption("-o", call.argument<String>("path")!!)
                            yt().execute(r)
                            true
                        }
                        "update" -> { yt().updateYoutubeDL(applicationContext); true }
                        else -> null
                    }
                    runOnUiThread { res.success(out) }
                } catch (t: Throwable) {
                    runOnUiThread { res.error("E", t.message, null) }
                }
            }.start()
        }
    }
}
