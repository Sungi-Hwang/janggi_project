package com.nightsynclabs.janggihansu

import android.app.Activity
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "janggi_hansu/board_capture")
        channel?.setMethodCallHandler { call, result ->
            when {
                call.method != "pick" -> result.notImplemented()
                pending != null -> result.error("busy", null, null)
                else -> {
                    pending = result
                    try {
                        val action = if (Build.VERSION.SDK_INT >= 33) {
                            MediaStore.ACTION_PICK_IMAGES
                        } else {
                            Intent.ACTION_OPEN_DOCUMENT
                        }
                        val intent = Intent(action).apply {
                            type = "image/*"
                            putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                            if (action == Intent.ACTION_OPEN_DOCUMENT) addCategory(Intent.CATEGORY_OPENABLE)
                        }
                        startActivityForResult(intent, PICK_CAPTURE)
                    } catch (_: Exception) {
                        pending = null
                        result.error("unavailable", null, null)
                    }
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        pending?.success(null)
        pending = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Deprecated("FlutterActivity delegates plugin results through this method")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK_CAPTURE) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pending ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending = null
            result.success(null)
            return
        }
        thread {
            val bytes = try {
                readCapture(uri)
            } catch (_: Exception) {
                null
            }
            runOnUiThread {
                if (pending === result) {
                    pending = null
                    if (bytes == null) result.error("invalid", null, null)
                    else result.success(bytes)
                }
            }
        }
    }

    // No persistent permission, file copies or uploads. Bound encoded and
    // decoded size before the selected image reaches Flutter's image codec.
    private fun readCapture(uri: Uri): ByteArray {
        require(uri.scheme == "content")
        val out = ByteArrayOutputStream()
        requireNotNull(contentResolver.openInputStream(uri)).use { input ->
            val buffer = ByteArray(16384)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                require(out.size() + n <= 12 * 1024 * 1024)
                out.write(buffer, 0, n)
            }
        }
        val bytes = out.toByteArray()
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        require(options.outWidth in 192..8192 && options.outHeight in 216..8192)
        require(options.outWidth.toLong() * options.outHeight <= 12000000L)
        require(options.outMimeType in setOf("image/jpeg", "image/png", "image/webp"))
        return bytes
    }

    companion object {
        private const val PICK_CAPTURE = 0x5188
    }
}
