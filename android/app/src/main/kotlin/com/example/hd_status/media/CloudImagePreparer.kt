package com.example.hd_status.media

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import androidx.exifinterface.media.ExifInterface
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Prepares a photo for the WhatsApp Cloud API (Mobile API spec §4.2):
 * JPEG only, at most [maxBytes], EXIF rotation baked into the pixels, and
 * the original resolution kept wherever the size limit allows.
 *
 * Order of attempts, per the spec:
 *  1. A JPEG that's already upright and small enough is copied as-is,
 *     with only its GPS tags removed (no second lossy pass).
 *  2. Otherwise re-encode at native resolution, quality 90 → 85 → 80.
 *  3. Still too big: cap the long side at 4096 px and try again, then step
 *     down further only if a 4096 px JPEG still can't fit.
 */
object CloudImagePreparer {
    private const val SPEC_LONG_SIDE = 4096
    private const val DECODE_CEILING = 8192 // memory guard for 50 MP+ sources
    private val QUALITIES = intArrayOf(90, 85, 80)

    private val GPS_TAGS = arrayOf(
        ExifInterface.TAG_GPS_LATITUDE, ExifInterface.TAG_GPS_LATITUDE_REF,
        ExifInterface.TAG_GPS_LONGITUDE, ExifInterface.TAG_GPS_LONGITUDE_REF,
        ExifInterface.TAG_GPS_ALTITUDE, ExifInterface.TAG_GPS_ALTITUDE_REF,
        ExifInterface.TAG_GPS_TIMESTAMP, ExifInterface.TAG_GPS_DATESTAMP,
        ExifInterface.TAG_GPS_PROCESSING_METHOD, ExifInterface.TAG_GPS_AREA_INFORMATION,
        ExifInterface.TAG_GPS_SPEED, ExifInterface.TAG_GPS_SPEED_REF,
        ExifInterface.TAG_GPS_IMG_DIRECTION, ExifInterface.TAG_GPS_IMG_DIRECTION_REF,
        ExifInterface.TAG_GPS_DEST_BEARING, ExifInterface.TAG_GPS_DEST_BEARING_REF,
    )

    fun prepare(inputPath: String, outputPath: String, maxBytes: Long): Map<String, Any> {
        val input = File(inputPath)
        require(input.exists()) { "File not found: $inputPath" }
        val out = File(outputPath)
        out.parentFile?.mkdirs()

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(inputPath, bounds)
        check(bounds.outWidth > 0 && bounds.outHeight > 0) { "Unreadable or unsupported image" }

        val exif = runCatching { ExifInterface(inputPath) }.getOrNull()
        val rotation = exif?.rotationDegrees ?: 0
        val flipped = exif?.isFlipped ?: false
        val isJpeg = bounds.outMimeType == "image/jpeg"

        if (isJpeg && rotation == 0 && !flipped && input.length() <= maxBytes) {
            input.copyTo(out, overwrite = true)
            stripLocation(out)
            return result(out, bounds.outWidth, bounds.outHeight, reencoded = false)
        }

        var bitmap = decodeUpright(inputPath, bounds, rotation, flipped)
        try {
            encodeWithin(bitmap, maxBytes)?.let { bytes ->
                out.writeBytes(bytes)
                return result(out, bitmap.width, bitmap.height, reencoded = true)
            }

            var longSide = minOf(SPEC_LONG_SIDE, max(bitmap.width, bitmap.height))
            while (longSide >= 1080) {
                val scaled = scaleToLongSide(bitmap, longSide)
                if (scaled !== bitmap) {
                    bitmap.recycle()
                    bitmap = scaled
                }
                encodeWithin(bitmap, maxBytes)?.let { bytes ->
                    out.writeBytes(bytes)
                    return result(out, bitmap.width, bitmap.height, reencoded = true)
                }
                longSide = (longSide * 0.85).roundToInt()
            }
            throw IllegalStateException("Couldn't fit this photo under the size limit")
        } finally {
            bitmap.recycle()
        }
    }

    private fun decodeUpright(path: String, bounds: BitmapFactory.Options, rotation: Int, flipped: Boolean): Bitmap {
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / sample > DECODE_CEILING) sample *= 2
        val decoded = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }) ?: throw IllegalStateException("Unreadable or unsupported image")

        // JPEG has no alpha: flatten transparent PNG/WebP areas onto white
        // instead of letting them encode as black.
        var bitmap = decoded
        if (decoded.hasAlpha()) {
            val flat = Bitmap.createBitmap(decoded.width, decoded.height, Bitmap.Config.ARGB_8888)
            Canvas(flat).apply {
                drawColor(Color.WHITE)
                drawBitmap(decoded, 0f, 0f, null)
            }
            decoded.recycle()
            bitmap = flat
        }

        if (rotation == 0 && !flipped) return bitmap
        val matrix = Matrix().apply {
            if (flipped) postScale(-1f, 1f)
            postRotate(rotation.toFloat())
        }
        val upright = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
        if (upright !== bitmap) bitmap.recycle()
        return upright
    }

    private fun encodeWithin(bitmap: Bitmap, maxBytes: Long): ByteArray? {
        for (q in QUALITIES) {
            val stream = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, q, stream)
            if (stream.size() <= maxBytes) return stream.toByteArray()
        }
        return null
    }

    private fun scaleToLongSide(bitmap: Bitmap, longSide: Int): Bitmap {
        val current = max(bitmap.width, bitmap.height)
        if (current <= longSide) return bitmap
        val scale = longSide.toFloat() / current
        return Bitmap.createScaledBitmap(
            bitmap,
            (bitmap.width * scale).roundToInt(),
            (bitmap.height * scale).roundToInt(),
            true,
        )
    }

    private fun stripLocation(file: File) {
        runCatching {
            val exif = ExifInterface(file.absolutePath)
            GPS_TAGS.forEach { exif.setAttribute(it, null) }
            exif.saveAttributes()
        }
    }

    private fun result(file: File, width: Int, height: Int, reencoded: Boolean) = mapOf(
        "path" to file.absolutePath,
        "width" to width,
        "height" to height,
        "sizeBytes" to file.length(),
        "reencoded" to reencoded,
    )
}
