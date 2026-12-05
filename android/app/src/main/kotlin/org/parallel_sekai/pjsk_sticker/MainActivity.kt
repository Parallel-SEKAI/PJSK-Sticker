package org.parallel_sekai.pjsk_sticker

import android.content.ContentValues
import android.os.Build
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private companion object {
        const val CHANNEL = "org.parallel_sekai.pjsk_sticker/media_store"
        const val ALBUM_DIRECTORY = "PJSK Sticker"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveImage" -> saveImage(call, result)
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Writes a PNG into the shared Pictures collection through MediaStore.
     *
     * Going through MediaStore keeps the image visible in the gallery without
     * the app having to own the file, and avoids the deprecated
     * `WRITE_EXTERNAL_STORAGE` flow on Android 10+. `RELATIVE_PATH` and
     * `IS_PENDING` only exist from API 29, so they are guarded inline and the
     * older path inserts into the collection root instead.
     */
    private fun saveImage(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        val fileName = call.argument<String>("fileName")
        val albumName = call.argument<String>("albumName") ?: ALBUM_DIRECTORY

        if (bytes == null || fileName.isNullOrBlank()) {
            result.error("invalid_arguments", "bytes and fileName are required", null)
            return
        }

        val resolver = applicationContext.contentResolver
        val values =
            ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/$albumName")
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
            }

        val uri =
            try {
                resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            } catch (error: Exception) {
                result.error("save_failed", error.message ?: "Insert failed", null)
                return
            }

        if (uri == null) {
            result.error("save_failed", "MediaStore rejected the insert", null)
            return
        }

        try {
            val stream =
                resolver.openOutputStream(uri)
                    ?: throw IllegalStateException("Could not open the destination stream")
            stream.use { it.write(bytes) }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val publish = ContentValues().apply {
                    put(MediaStore.Images.Media.IS_PENDING, 0)
                }
                resolver.update(uri, publish, null, null)
            }
            result.success(uri.toString())
        } catch (error: Exception) {
            // Never leave a half-written row behind in the gallery.
            resolver.delete(uri, null, null)
            result.error("save_failed", error.message ?: "Could not write the image", null)
        }
    }
}
