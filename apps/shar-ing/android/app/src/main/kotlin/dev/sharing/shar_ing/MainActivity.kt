package dev.sharing.shar_ing

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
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
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

class MainActivity : FlutterActivity() {
    private val storageChannelName = "dev.sharing.shar_ing/storage"
    private val filesChannelName = "dev.sharing.shar_ing/files"
    private var multicastLock: WifiManager.MulticastLock? = null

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
