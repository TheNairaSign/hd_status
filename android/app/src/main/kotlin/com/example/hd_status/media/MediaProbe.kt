package com.example.hd_status.media

import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import androidx.exifinterface.media.ExifInterface
import java.io.File

/** Read-only metadata probe — no transformation, no I/O beyond reading the
 * one file. Wraps MediaMetadataRetriever for video and BitmapFactory/Exif
 * for images, per the plan's Phase 3. */
class MediaProbe {
    fun probe(filePath: String, cacheDir: File? = null): Map<String, Any?> {
        val file = File(filePath)
        if (!file.exists()) throw IllegalArgumentException("File not found: $filePath")
        val sizeBytes = file.length()
        val mime = guessMimeType(filePath)

        return if (mime?.startsWith("video/") == true) {
            probeVideo(filePath, mime, sizeBytes, cacheDir)
        } else {
            probeImage(filePath, mime, sizeBytes)
        }
    }

    private fun probeVideo(filePath: String, mime: String, sizeBytes: Long, cacheDir: File? = null): Map<String, Any?> {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(filePath)
            val durationMs = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()
                ?: throw IllegalStateException("Unreadable/unsupported video")
            val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull()
            val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull()
            val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            // Overall bitrate in bits/s, used to never encode above what the
            // source came in with. Null when the container doesn't say.
            val bitrate = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toIntOrNull()

            var thumbnailPath: String? = null
            if (cacheDir != null) {
                try {
                    val frame = retriever.getFrameAtTime(1000000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC) ?: retriever.frameAtTime
                    if (frame != null) {
                        val thumbFile = File(cacheDir, "thumb_${File(filePath).name}_${System.currentTimeMillis()}.jpg")
                        java.io.FileOutputStream(thumbFile).use { out ->
                            frame.compress(android.graphics.Bitmap.CompressFormat.JPEG, 85, out)
                        }
                        thumbnailPath = thumbFile.absolutePath
                    }
                } catch (_: Exception) {
                    // Thumbnail extraction non-fatal
                }
            }

            return mapOf(
                "type" to "video",
                "mimeType" to mime,
                "width" to width,
                "height" to height,
                "durationMs" to durationMs,
                "rotationDegrees" to rotation,
                "sizeBytes" to sizeBytes,
                "bitrate" to bitrate,
                "thumbnailPath" to thumbnailPath,
            )
        } finally {
            retriever.release()
        }
    }

    private fun probeImage(filePath: String, mime: String?, sizeBytes: Long): Map<String, Any?> {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(filePath, options)
        if (options.outWidth <= 0 || options.outHeight <= 0) {
            throw IllegalStateException("Unreadable/unsupported image")
        }

        var rotation = 0
        try {
            val exif = ExifInterface(filePath)
            rotation = when (exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90
                ExifInterface.ORIENTATION_ROTATE_180 -> 180
                ExifInterface.ORIENTATION_ROTATE_270 -> 270
                else -> 0
            }
        } catch (e: Exception) {
            // No EXIF block, or unreadable — orientation stays 0, not fatal.
        }

        return mapOf(
            "type" to "image",
            "mimeType" to (mime ?: options.outMimeType),
            "width" to options.outWidth,
            "height" to options.outHeight,
            "durationMs" to null,
            "rotationDegrees" to rotation,
            "sizeBytes" to sizeBytes,
        )
    }

    private fun guessMimeType(filePath: String): String? {
        return when (filePath.substringAfterLast('.', "").lowercase()) {
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "webp" -> "image/webp"
            "heic", "heif" -> "image/heic"
            "mp4" -> "video/mp4"
            "mov" -> "video/quicktime"
            "webm" -> "video/webm"
            "3gp" -> "video/3gpp"
            "mkv" -> "video/x-matroska"
            else -> null
        }
    }
}
