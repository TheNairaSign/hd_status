package com.example.hd_status.share

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import java.io.File

/**
 * Photos and videos shared *into* HD Status from the Gallery or another app
 * (ACTION_SEND / ACTION_SEND_MULTIPLE). Each content:// URI is copied into
 * `cacheDir/incoming/` so the Dart side gets a plain file path, like the
 * picker gives it. Files there are removed by the app's 24-hour temp cleanup.
 */
object IncomingShare {
    /** True for an intent this class can read. */
    fun isShare(intent: Intent?): Boolean =
        intent != null && (intent.action == Intent.ACTION_SEND || intent.action == Intent.ACTION_SEND_MULTIPLE)

    /** The shared streams, photos and videos only. */
    fun uris(context: Context, intent: Intent): List<Uri> {
        val all = when (intent.action) {
            Intent.ACTION_SEND -> listOfNotNull(streamExtra(intent))
            Intent.ACTION_SEND_MULTIPLE -> streamListExtra(intent)
            else -> emptyList()
        }
        return all.filter { uri ->
            val type = context.contentResolver.getType(uri) ?: intent.type ?: ""
            type.startsWith("image/") || type.startsWith("video/")
        }
    }

    /** Copies each URI into the incoming folder. Slow for big videos: call off the main thread. */
    fun copyAll(context: Context, uris: List<Uri>): List<Map<String, String>> {
        val dir = File(context.cacheDir, "incoming").apply { mkdirs() }
        return uris.mapIndexedNotNull { i, uri ->
            try {
                val name = displayName(context, uri) ?: "shared_$i"
                val dest = File(dir, "${System.currentTimeMillis()}_${i}_${safe(name)}")
                context.contentResolver.openInputStream(uri)?.use { input ->
                    dest.outputStream().use { output -> input.copyTo(output) }
                } ?: return@mapIndexedNotNull null
                mapOf(
                    "path" to dest.absolutePath,
                    "name" to name,
                    "mimeType" to (context.contentResolver.getType(uri) ?: ""),
                )
            } catch (e: Exception) {
                null
            }
        }
    }

    private fun displayName(context: Context, uri: Uri): String? =
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) c.getString(0) else null
        } ?: uri.lastPathSegment

    private fun safe(name: String) = name.replace(Regex("[^A-Za-z0-9._-]"), "_").take(80)

    @Suppress("DEPRECATION")
    private fun streamExtra(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else intent.getParcelableExtra(Intent.EXTRA_STREAM)

    @Suppress("DEPRECATION")
    private fun streamListExtra(intent: Intent): List<Uri> =
        (if (Build.VERSION.SDK_INT >= 33) intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)) ?: emptyList()
}
