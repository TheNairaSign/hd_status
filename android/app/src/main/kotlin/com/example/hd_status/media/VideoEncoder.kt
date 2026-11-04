/*
 * Hardware-accelerated encode via Media3 Transformer/MediaCodec — not
 * FFmpeg/x264. Rate control is therefore bitrate-based (VBR against the
 * Dart-computed target), not CRF; see the plan's "Video compression
 * algorithm" section for why that's the deliberate choice here.
 *
 * One job at a time (matches the app's single active Processing/Splitting
 * screen); starting a new encode implicitly cancels any in-flight one.
 *
 * Frame rate: HD posts (cloudCompatible) are capped at 30fps with
 * Media3's FrameDropEffect, which the server outputs anyway, so a 60fps
 * source doesn't spend half the bitrate on frames that get dropped later.
 * The on-device path still keeps the source frame rate. Whether the output
 * really is 30fps needs checking on a real device (brief, server-encode
 * section §2).
 */
package com.example.hd_status.media

import android.content.Context
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.os.Build
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.FrameDropEffect
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.InAppMp4Muxer
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import java.io.File

private const val MAX_HD_FPS = 30f

@UnstableApi
class VideoEncoder(private val context: Context) {
    private var transformer: Transformer? = null
    private val handler = Handler(Looper.getMainLooper())
    private var progressRunnable: Runnable? = null

    interface Listener {
        fun onProgress(progress: Float)
        fun onCompleted(outputPath: String)
        fun onError(message: String)
    }

    /**
     * @param inputPath source file (already staged — any readable path).
     * @param outputPath destination; parent directory created if needed,
     *   any existing file at this path is overwritten.
     * @param targetWidth/targetHeight 0 means "no resize" (container/codec
     *   change only); non-zero must already be aspect-correct and even —
     *   see OptimizationEngine, which computes these preserving aspect
     *   ratio and never upscaling.
     * @param targetVideoKbps requested average video bitrate in kbps; <= 0
     *   means "let the platform encoder pick its own default for the
     *   resolution" instead of requesting one explicitly.
     * @param startMs/endMs clip trim in milliseconds; -1/-1 means the whole
     *   file (used by the segment splitter in Phase 6 to cut one segment
     *   per encode pass instead of a separate split-then-reencode step).
     * @param cloudCompatible output for the WhatsApp Cloud API (HD posts):
     *   forces H.264 video + AAC audio (otherwise an HEVC source would stay
     *   HEVC, which the Cloud API rejects) and uses Media3's in-app MP4
     *   muxer, which writes the moov atom at the front (faststart); the
     *   framework MediaMuxer writes it at the end.
     *
     *   Profile caveat: the spec asks for H.264 Main/Baseline. Media3's
     *   DefaultEncoderFactory (1.4 through at least 1.10) overrides any requested profile with
     *   High on API 29+ (adjustMediaFormatForH264EncoderSettings), so the
     *   output is High profile, but always WITHOUT B-frames (it never sets
     *   KEY_MAX_B_FRAMES on 29+, and sets KEY_LATENCY=1 on 26-28), which is
     *   the failure mode Meta's warning is actually about.
     */
    fun encode(
        inputPath: String,
        outputPath: String,
        targetWidth: Int,
        targetHeight: Int,
        targetVideoKbps: Int,
        startMs: Long,
        endMs: Long,
        cloudCompatible: Boolean,
        listener: Listener,
    ) {
        cancel()

        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()
        if (outFile.exists()) outFile.delete()

        var mediaItemBuilder = MediaItem.Builder().setUri(Uri.fromFile(File(inputPath)))
        if (startMs >= 0 && endMs > startMs) {
            mediaItemBuilder = mediaItemBuilder.setClippingConfiguration(
                MediaItem.ClippingConfiguration.Builder()
                    .setStartPositionMs(startMs)
                    .setEndPositionMs(endMs)
                    .build(),
            )
        }

        val editedItemBuilder = EditedMediaItem.Builder(mediaItemBuilder.build())
        val videoEffects = mutableListOf<Effect>()
        if (cloudCompatible) {
            // Drops frames down to 30fps; sources at or below 30fps keep
            // all their frames.
            videoEffects += FrameDropEffect.createDefaultFrameDropEffect(MAX_HD_FPS)
        }
        if (targetWidth > 0 && targetHeight > 0) {
            videoEffects += Presentation.createForWidthAndHeight(targetWidth, targetHeight, Presentation.LAYOUT_SCALE_TO_FIT)
        }
        if (videoEffects.isNotEmpty()) {
            editedItemBuilder.setEffects(Effects(emptyList(), videoEffects))
        }

        val transformerBuilder = Transformer.Builder(context)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    stopProgressPolling()
                    listener.onCompleted(outputPath)
                }

                override fun onError(
                    composition: Composition,
                    exportResult: ExportResult,
                    exportException: ExportException,
                ) {
                    stopProgressPolling()
                    outFile.delete()
                    listener.onError(exportException.message ?: "Encode failed")
                }
            })

        if (cloudCompatible) {
            transformerBuilder
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .setMuxerFactory(InAppMp4Muxer.Factory())
        }

        if (targetVideoKbps > 0) {
            // Average-bitrate VBR against the Dart-computed budget — see the
            // plan's "Video compression algorithm" section for why this is
            // the bitrate-budget approach rather than CRF (MediaCodec's
            // hardware encoders don't expose CRF the way x264 does).
            val settings = VideoEncoderSettings.Builder().setBitrate(targetVideoKbps * 1000)
            if (cloudCompatible && hardwareAvcSupportsCbr) {
                // Constant bitrate for HD posts: the Cloud API has a hard
                // 16 MB cap, and Android 13+'s video quality floor
                // (libmediaformatshaper VQApply, "minquality: applies only
                // to VBR encoding") silently raises VBR requests — on a
                // MediaTek/Xiaomi device it turned 2.9 Mbps into 4.7 Mbps,
                // so a 24 s clip could never get under the cap. Only asked
                // for when a hardware H.264 encoder supports CBR: Media3
                // filters encoders by bitrate mode with no fallback, so an
                // unsupported mode would fail or land on the slow software
                // encoder. Without it, the Dart side steps resolution down.
                settings.setBitrateMode(MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR)
            }
            val encoderFactory = DefaultEncoderFactory.Builder(context)
                .setRequestedVideoEncoderSettings(settings.build())
                .build()
            transformerBuilder.setEncoderFactory(encoderFactory)
        }

        val t = transformerBuilder.build()
        transformer = t
        t.start(editedItemBuilder.build(), outputPath)
        startProgressPolling(listener)
    }

    /** Whether any hardware H.264 encoder on this device offers CBR. */
    private val hardwareAvcSupportsCbr: Boolean by lazy {
        runCatching {
            MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { info ->
                info.isEncoder &&
                    info.supportedTypes.any { it.equals(MimeTypes.VIDEO_H264, ignoreCase = true) } &&
                    isHardware(info) &&
                    info.getCapabilitiesForType(MimeTypes.VIDEO_H264).encoderCapabilities
                        ?.isBitrateModeSupported(MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR) == true
            }
        }.getOrDefault(false)
    }

    private fun isHardware(info: MediaCodecInfo): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) return info.isHardwareAccelerated
        val name = info.name.lowercase()
        return !name.startsWith("omx.google.") && !name.startsWith("c2.android.")
    }

    /** Cancels any in-flight job and deletes its partial output. */
    fun cancel() {
        stopProgressPolling()
        transformer?.cancel()
        transformer = null
    }

    private fun startProgressPolling(listener: Listener) {
        val holder = ProgressHolder()
        val runnable = object : Runnable {
            override fun run() {
                val t = transformer ?: return
                t.getProgress(holder)
                listener.onProgress((holder.progress.coerceIn(0, 100)) / 100f)
                handler.postDelayed(this, 200)
            }
        }
        progressRunnable = runnable
        handler.postDelayed(runnable, 200)
    }

    private fun stopProgressPolling() {
        progressRunnable?.let { handler.removeCallbacks(it) }
        progressRunnable = null
    }
}
