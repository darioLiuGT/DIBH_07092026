package com.example.dibh_demo

import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "dibh_demo/downloads"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveCsvToDownloads" -> {
                    val fileName = call.argument<String>("fileName")
                    val content = call.argument<String>("content")

                    if (fileName.isNullOrBlank() || content == null) {
                        result.error(
                            "invalid_args",
                            "fileName and content are required.",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        val savedPath = saveCsvToDownloads(fileName, content)
                        result.success(savedPath)
                    } catch (error: Exception) {
                        result.error(
                            "save_failed",
                            error.message,
                            null
                        )
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun saveCsvToDownloads(fileName: String, content: String): String {
        val resolver = applicationContext.contentResolver
        val downloadsCollection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val contentValues = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, fileName)
            put(MediaStore.Downloads.MIME_TYPE, "text/csv")
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
        }

        val itemUri = resolver.insert(downloadsCollection, contentValues)
            ?: throw IOException("Could not create a Downloads entry.")

        try {
            resolver.openOutputStream(itemUri)?.use { outputStream ->
                outputStream.write(content.toByteArray(Charsets.UTF_8))
                outputStream.flush()
            } ?: throw IOException("Could not open the Downloads output stream.")

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val readyValues = ContentValues().apply {
                    put(MediaStore.Downloads.IS_PENDING, 0)
                }
                resolver.update(itemUri, readyValues, null, null)
            }
        } catch (error: Exception) {
            resolver.delete(itemUri, null, null)
            throw error
        }

        return "${Environment.getExternalStorageDirectory().absolutePath}/${Environment.DIRECTORY_DOWNLOADS}/$fileName"
    }
}
