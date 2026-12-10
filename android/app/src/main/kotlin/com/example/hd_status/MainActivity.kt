package com.example.hd_status

import androidx.media3.common.util.UnstableApi
import com.example.hd_status.install.InstallReferrer
import com.example.hd_status.media.CloudImagePreparer
import com.example.hd_status.media.FilmstripExtractor
import com.example.hd_status.media.MediaProbe
import com.example.hd_status.media.StorageInfo
import com.example.hd_status.media.VideoEncoder
import com.example.hd_status.share.IncomingShare
import com.example.hd_status.share.ShareFileStaging
import com.example.hd_status.share.WhatsAppStatusSharer
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

private const val WHATSAPP_CHANNEL = "com.example.hd_status/whatsapp_status"
private const val MEDIA_PROBE_CHANNEL = "com.example.hd_status/media_probe"
private const val VIDEO_ENCODER_CHANNEL = "com.example.hd_status/video_encoder"
private const val VIDEO_ENCODER_EVENTS = "com.example.hd_status/video_encoder_events"
private const val STORAGE_CHANNEL = "com.example.hd_status/storage"
private const val CLOUD_MEDIA_CHANNEL = "com.example.hd_status/cloud_media"
private const val INSTALL_CHANNEL = "com.example.hd_status/install"
private const val INCOMING_SHARE_CHANNEL = "com.example.hd_status/incoming_share"

//@OptIn(UnstableApi::class)
class MainActivity : FlutterActivity() {
    private var encoderEventSink: EventChannel.EventSink? = null
    private var incomingChannel: MethodChannel? = null

    /** A share that arrived before Dart asked for it (cold start). */
    private var pendingShare: Intent? = null
    private val shareExecutor = java.util.concurrent.Executors.newSingleThreadExecutor()

    @androidx.annotation.OptIn(UnstableApi::class)
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Must be the Activity, not applicationContext: WhatsAppStatusSharer
        // calls startActivity() without FLAG_ACTIVITY_NEW_TASK (matching the
        // reference sample's behavior), which throws
        // "Calling startActivity() from outside of an Activity context
        // requires FLAG_ACTIVITY_NEW_TASK" when given a non-Activity Context.
        val sharer = WhatsAppStatusSharer(this)
        val mediaProbe = MediaProbe()
        val videoEncoder = VideoEncoder(applicationContext)

        val backgroundExecutor = java.util.concurrent.Executors.newSingleThreadExecutor()

        if (IncomingShare.isShare(intent)) pendingShare = intent
        incomingChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, INCOMING_SHARE_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    // Dart asks once it's ready; answers with the files of a
                    // share that launched the app, or an empty list.
                    "takePending" -> {
                        val share = pendingShare
                        pendingShare = null
                        if (share == null) result.success(emptyList<Map<String, String>>())
                        else copyShare(share) { files -> result.success(files) }
                    }
                    else -> result.notImplemented()
                }
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_PROBE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "probe" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath == null) {
                        result.error("bad_args", "filePath is required", null)
                        return@setMethodCallHandler
                    }
                    backgroundExecutor.execute {
                        try {
                            val probeResult = mediaProbe.probe(filePath, applicationContext.cacheDir)
                            runOnUiThread {
                                result.success(probeResult)
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("probe_failed", e.message, null)
                            }
                        }
                    }
                }
                "filmstrip" -> {
                    val filePath = call.argument<String>("filePath")
                    val frameCount = call.argument<Int>("frameCount") ?: 0
                    if (filePath == null) {
                        result.error("bad_args", "filePath is required", null)
                        return@setMethodCallHandler
                    }
                    backgroundExecutor.execute {
                        try {
                            val frames = FilmstripExtractor.extractFrames(filePath, applicationContext.cacheDir, frameCount)
                            runOnUiThread {
                                result.success(frames)
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("filmstrip_failed", e.message, null)
                            }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WHATSAPP_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "installedWhatsAppPackages" -> {
                    result.success(sharer.installedWhatsAppPackages())
                }

                "shareToStatus" -> {
                    val filePath = call.argument<String>("filePath")
                    val fileName = call.argument<String>("fileName")
                    val mimeType = call.argument<String>("mimeType")
                    val targetPackage = call.argument<String>("targetPackage")
                    if (filePath == null || fileName == null || mimeType == null || targetPackage == null) {
                        result.error("bad_args", "filePath, fileName, mimeType and targetPackage are required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val staged = ShareFileStaging.stageForShare(applicationContext, filePath, fileName)
                        val attempted = sharer.shareToStatus(staged, mimeType, targetPackage)
                        result.success(attempted)
                    } catch (e: Exception) {
                        result.error("share_failed", e.message, null)
                    }
                }

                "shareGeneric" -> {
                    val filePath = call.argument<String>("filePath")
                    val fileName = call.argument<String>("fileName")
                    val mimeType = call.argument<String>("mimeType")
                    if (filePath == null || fileName == null || mimeType == null) {
                        result.error("bad_args", "filePath, fileName and mimeType are required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val staged = ShareFileStaging.stageForShare(applicationContext, filePath, fileName)
                        sharer.shareGeneric(staged, mimeType)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("share_failed", e.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, VIDEO_ENCODER_EVENTS).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    encoderEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    encoderEventSink = null
                }
            },
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VIDEO_ENCODER_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startEncode" -> {
                    val inputPath = call.argument<String>("inputPath")
                    val outputPath = call.argument<String>("outputPath")
                    val targetWidth = call.argument<Int>("targetWidth") ?: 0
                    val targetHeight = call.argument<Int>("targetHeight") ?: 0
                    val targetVideoKbps = call.argument<Int>("targetVideoKbps") ?: 0
                    val startMs = (call.argument<Number>("startMs") ?: -1).toLong()
                    val endMs = (call.argument<Number>("endMs") ?: -1).toLong()
                    val cloudCompatible = call.argument<Boolean>("cloudCompatible") ?: false
                    if (inputPath == null || outputPath == null) {
                        result.error("bad_args", "inputPath and outputPath are required", null)
                        return@setMethodCallHandler
                    }
                    videoEncoder.encode(
                        inputPath,
                        outputPath,
                        targetWidth,
                        targetHeight,
                        targetVideoKbps,
                        startMs,
                        endMs,
                        cloudCompatible,
                        object : VideoEncoder.Listener {
                            override fun onProgress(progress: Float) {
                                encoderEventSink?.success(mapOf("type" to "progress", "progress" to progress))
                            }

                            override fun onCompleted(outputPath: String) {
                                encoderEventSink?.success(mapOf("type" to "completed", "outputPath" to outputPath))
                            }

                            override fun onError(message: String) {
                                encoderEventSink?.success(mapOf("type" to "error", "message" to message))
                            }
                        },
                    )
                    result.success(null)
                }

                "cancelEncode" -> {
                    videoEncoder.cancel()
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CLOUD_MEDIA_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "prepareImage" -> {
                    val inputPath = call.argument<String>("inputPath")
                    val outputPath = call.argument<String>("outputPath")
                    val maxBytes = (call.argument<Number>("maxBytes") ?: 0).toLong()
                    if (inputPath == null || outputPath == null || maxBytes <= 0) {
                        result.error("bad_args", "inputPath, outputPath and maxBytes are required", null)
                        return@setMethodCallHandler
                    }
                    backgroundExecutor.execute {
                        try {
                            val prepared = CloudImagePreparer.prepare(inputPath, outputPath, maxBytes)
                            runOnUiThread { result.success(prepared) }
                        } catch (e: Throwable) {
                            // Throwable, not Exception: a decode of a huge
                            // photo can OOM, and that must reach Dart as a
                            // normal failure rather than kill the process.
                            runOnUiThread { result.error("prepare_failed", e.message, null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, INSTALL_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "installReferrer" -> InstallReferrer.fetch(applicationContext) { referrer ->
                    runOnUiThread { result.success(referrer) }
                }
                // Optional registration details (spec §2.1 deviceModel/osVersion).
                "deviceInfo" -> result.success(
                    mapOf("model" to android.os.Build.MODEL, "osVersion" to android.os.Build.VERSION.RELEASE),
                )
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORAGE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "freeBytes" -> {
                    result.success(StorageInfo.freeBytes(applicationContext.cacheDir.path))
                }
                else -> result.notImplemented()
            }
        }
    }

    /** A share while the app is already running: push it to Dart. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (!IncomingShare.isShare(intent)) return
        setIntent(intent)
        copyShare(intent) { files -> if (files.isNotEmpty()) incomingChannel?.invokeMethod("shared", files) }
    }

    private fun copyShare(share: Intent, done: (List<Map<String, String>>) -> Unit) {
        val uris = IncomingShare.uris(this, share)
        shareExecutor.execute {
            val files = IncomingShare.copyAll(applicationContext, uris)
            runOnUiThread { done(files) }
        }
    }
}
