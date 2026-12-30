package dev.sharing.shar_ing

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : FlutterActivity() {
    private val storageChannelName = "dev.sharing.shar_ing/storage"
    private val filesChannelName = "dev.sharing.shar_ing/files"
    private val mirrorChannelName = "dev.sharing.shar_ing/mirror"
    private val mirrorFramesChannelName = "dev.sharing.shar_ing/mirror_frames"
    private val mirrorAudioChannelName = "dev.sharing.shar_ing/mirror_audio"
    private val screenCaptureRequestCode = 49155
    private val recordAudioRequestCode = 49156

    private var multicastLock: WifiManager.MulticastLock? = null
    private var pendingCaptureResult: MethodChannel.Result? = null
    private var pendingCaptureMaxWidth: Int = 540
    private var pendingCaptureFps: Int = 15
    private var pendingCaptureQuality: Int = 65
    private var mirrorFrameSink: EventChannel.EventSink? = null
    private var mirrorAudioSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        acquireMulticastLock()
    }

    override fun onDestroy() {
        releaseMulticastLock()
        super.onDestroy()
    }

    private fun acquireMulticastLock() {
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            multicastLock = wifi?.createMulticastLock("shar-ing-mdns")?.apply {
                setReferenceCounted(true)
                acquire()
            }
        } catch (_: Exception) {
            // Best-effort multicast lock for LAN mDNS discovery
        }
    }

    private fun releaseMulticastLock() {
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {
        }
        multicastLock = null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasExternalStorageAccess" -> {
                        result.success(hasExternalStorageAccess())
                    }
                    "requestExternalStorageAccess" -> {
                        requestExternalStorageAccess()
                        result.success(true)
                    }
                    "getPublicStoragePaths" -> {
                        val root = Environment.getExternalStorageDirectory().absolutePath
                        val paths = linkedMapOf(
                            "DCIM/Camera" to File(root, "DCIM/Camera").absolutePath,
                            "DCIM/SHAR-ING" to File(root, "DCIM/SHAR-ING").absolutePath,
                            "Pictures/SHAR-ING" to File(root, "Pictures/SHAR-ING").absolutePath,
                            "Download/SHAR-ING" to File(root, "Download/SHAR-ING").absolutePath
                        )
                        result.success(paths)
                    }
                    "scanMediaFiles" -> {
                        val rawPaths = call.argument<List<String>>("paths") ?: emptyList()
                        if (rawPaths.isNotEmpty()) {
                            MediaScannerConnection.scanFile(
                                applicationContext,
                                rawPaths.toTypedArray(),
                                null,
                                null
                            )
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, filesChannelName)
            .setMethodCallHandler { call, result ->
                val path = call.argument<String>("path") ?: ""
                if (path.isEmpty()) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "openFile", "revealInFolder" -> {
                        result.success(openLocalMediaFile(path))
                    }
                    "shareFile" -> {
                        result.success(shareLocalMediaFile(path))
                    }
                    "getVideoThumbnail" -> {
                        Thread {
                            val bytes = extractVideoThumbnail(path)
                            Handler(Looper.getMainLooper()).post {
                                result.success(bytes)
                            }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, mirrorFramesChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    mirrorFrameSink = events
                    ScreenCaptureService.onFrameCaptured = { jpeg ->
                        mainHandler.post {
                            mirrorFrameSink?.success(jpeg)
                        }
                    }
                    ScreenCaptureService.onCaptureStopped = {
                        mainHandler.post {
                            mirrorFrameSink?.endOfStream()
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    ScreenCaptureService.onFrameCaptured = null
                    ScreenCaptureService.onCaptureStopped = null
                    mirrorFrameSink = null
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, mirrorAudioChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    mirrorAudioSink = events
                    ScreenCaptureService.onAudioCaptured = { pcm ->
                        mainHandler.post {
                            mirrorAudioSink?.success(pcm)
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    ScreenCaptureService.onAudioCaptured = null
                    mirrorAudioSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mirrorChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestScreenCapture" -> {
                        pendingCaptureMaxWidth = call.argument<Int>("maxWidth") ?: 540
                        pendingCaptureFps = call.argument<Int>("fps") ?: 15
                        pendingCaptureQuality = call.argument<Int>("quality") ?: 65
                        pendingCaptureResult = result
                        val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                        val captureIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            mgr.createScreenCaptureIntent(
                                MediaProjectionConfig.createConfigForDefaultDisplay()
                            )
                        } else {
                            mgr.createScreenCaptureIntent()
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(captureIntent, screenCaptureRequestCode)
                    }
                    "stopScreenCapture" -> {
                        val stopIntent = Intent(this, ScreenCaptureService::class.java).apply {
                            action = ScreenCaptureService.ACTION_STOP
                        }
                        startService(stopIntent)
                        result.success(true)
                    }
                    "isAccessibilityEnabled" -> {
                        result.success(RemoteControlAccessibilityService.instance != null)
                    }
                    "openAccessibilitySettings" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                        } catch (_: Exception) {
                        }
                        result.success(true)
                    }
                    "performRemoteAction" -> {
                        val action = call.argument<String>("action") ?: ""
                        if (action == "set_audio_enabled") {
                            val enabled = call.argument<Boolean>("enabled") ?: false
                            if (enabled && ContextCompat.checkSelfPermission(
                                    this,
                                    Manifest.permission.RECORD_AUDIO
                                ) != PackageManager.PERMISSION_GRANTED
                            ) {
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.RECORD_AUDIO),
                                    recordAudioRequestCode
                                )
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            ScreenCaptureService.setAudioEnabled(enabled)
                            result.success(true)
                            return@setMethodCallHandler
                        }

                        val service = RemoteControlAccessibilityService.instance
                        if (service == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val ok = when (action) {
                            "tap" -> {
                                val x = (call.argument<Number>("x_norm") ?: 0.5).toFloat()
                                val y = (call.argument<Number>("y_norm") ?: 0.5).toFloat()
                                service.performTap(x, y)
                            }
                            "swipe" -> {
                                val sx = (call.argument<Number>("start_x") ?: 0.5).toFloat()
                                val sy = (call.argument<Number>("start_y") ?: 0.5).toFloat()
                                val ex = (call.argument<Number>("end_x") ?: 0.5).toFloat()
                                val ey = (call.argument<Number>("end_y") ?: 0.5).toFloat()
                                val dur = (call.argument<Number>("duration_ms") ?: 250).toLong()
                                service.performSwipe(sx, sy, ex, ey, dur)
                            }
                            "global_action" -> {
                                val kind = call.argument<String>("kind") ?: ""
                                service.performSystemAction(kind)
                            }
                            "set_screen_dim" -> {
                                val enabled = call.argument<Boolean>("enabled") ?: false
                                service.setScreenDim(enabled)
                            }
                            else -> false
                        }
                        result.success(ok)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == screenCaptureRequestCode) {
            val callback = pendingCaptureResult
            pendingCaptureResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {
                val dm = resources.displayMetrics
                val scale = pendingCaptureMaxWidth.toFloat() / dm.widthPixels.toFloat().coerceAtLeast(1f)
                val w = pendingCaptureMaxWidth and 0xFFFFFFFE.toInt()
                val h = (dm.heightPixels * scale).toInt().coerceAtLeast(240) and 0xFFFFFFFE.toInt()

                val serviceIntent = Intent(this, ScreenCaptureService::class.java).apply {
                    action = ScreenCaptureService.ACTION_START
                    putExtra(ScreenCaptureService.EXTRA_RESULT_CODE, resultCode)
                    putExtra(ScreenCaptureService.EXTRA_RESULT_DATA, data)
                    putExtra(ScreenCaptureService.EXTRA_MAX_WIDTH, pendingCaptureMaxWidth)
                    putExtra(ScreenCaptureService.EXTRA_FPS, pendingCaptureFps)
                    putExtra(ScreenCaptureService.EXTRA_QUALITY, pendingCaptureQuality)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(serviceIntent)
                } else {
                    startService(serviceIntent)
                }
                callback?.success(mapOf("granted" to true, "width" to w, "height" to h))
            } else {
                callback?.success(mapOf("granted" to false, "width" to 0, "height" to 0))
            }
        }
    }

    private fun extractVideoThumbnail(path: String): ByteArray? {
        val retriever = MediaMetadataRetriever()
        return try {
            val file = File(path)
            if (!file.exists()) return null
            retriever.setDataSource(path)
            val bitmap: Bitmap? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                retriever.getScaledFrameAtTime(
                    500_000L,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    360,
                    360
                ) ?: retriever.getScaledFrameAtTime(
                    0L,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    360,
                    360
                )
            } else {
                retriever.getFrameAtTime(500_000L) ?: retriever.getFrameAtTime(0L)
            }
            if (bitmap == null) return null
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, 75, out)
            bitmap.recycle()
            out.toByteArray()
        } catch (_: Exception) {
            null
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun shareLocalMediaFile(path: String): Boolean {
        return try {
            val file = File(path)
            if (!file.exists()) return false
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file
            )
            val ext = file.extension.lowercase()
            val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "*/*"
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = mime
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(sendIntent, "Compartir archivo").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openLocalMediaFile(path: String): Boolean {
        return try {
            val file = File(path)
            if (!file.exists()) return false
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file
            )
            val ext = file.extension.lowercase()
            val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "*/*"
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, mime)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun hasExternalStorageAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.WRITE_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun requestExternalStorageAccess() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val intent = Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName")
                )
                startActivity(intent)
            } catch (_: Exception) {
                val fallback = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
                startActivity(fallback)
            }
        } else {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                1001
            )
        }
    }
}
