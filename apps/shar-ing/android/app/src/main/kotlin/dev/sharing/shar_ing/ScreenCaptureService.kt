package dev.sharing.shar_ing

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.Image
import android.media.ImageReader
import android.media.audiofx.DynamicsProcessing
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.SystemClock
import android.util.Log
import androidx.core.content.ContextCompat
import java.io.ByteArrayOutputStream
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Foreground service that captures the Android display via MediaProjection
 * and emits throttled JPEG frames to the registered frame listener.
 * Always drains ImageReader immediately (preventing 120Hz BufferQueue stalls)
 * and keeps the latest frame for trailing-edge delivery so the screen never freezes.
 */
class ScreenCaptureService : Service() {
    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var captureThread: HandlerThread? = null
    private var captureHandler: Handler? = null
    private var screenStateReceiver: BroadcastReceiver? = null

    private var captureWidth = 540
    private var captureHeight = 1170
    private var targetIntervalMs = 66L
    private var jpegQuality = 65
    private var lastFrameAtMs = 0L
    private var pendingBitmap: Bitmap? = null
    private var pendingFlushScheduled = false

    private var audioRecord: AudioRecord? = null
    private var audioThread: Thread? = null
    private val audioRunning = AtomicBoolean(false)
    private var speakerMuteEffect: DynamicsProcessing? = null
    private var previousMusicVolume: Int? = null

    private val flushPendingBitmapRunnable = Runnable {
        pendingFlushScheduled = false
        val bmp = pendingBitmap ?: return@Runnable
        pendingBitmap = null
        encodeAndSendBitmap(bmp)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action == ACTION_STOP) {
            stopCapture()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            stopSelf()
            return START_NOT_STICKY
        }

        // Always promote to foreground immediately when launched via startForegroundService().
        startForegroundNotification()

        val resultCode = intent.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
        val resultData: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(EXTRA_RESULT_DATA, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(EXTRA_RESULT_DATA)
        }
        val maxWidth = intent.getIntExtra(EXTRA_MAX_WIDTH, 540).coerceIn(240, 1080)
        val fps = intent.getIntExtra(EXTRA_FPS, 15).coerceIn(5, 30)
        jpegQuality = intent.getIntExtra(EXTRA_QUALITY, 65).coerceIn(30, 90)
        targetIntervalMs = (1000L / fps).coerceAtLeast(33L)

        if (resultCode != Activity.RESULT_OK || resultData == null) {
            stopSelf()
            return START_NOT_STICKY
        }

        startProjection(resultCode, resultData, maxWidth)
        return START_NOT_STICKY
    }

    private fun startForegroundNotification() {
        val channelId = "shar_ing_screen_mirror"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "SHAR-ING Screen Mirror",
                NotificationManager.IMPORTANCE_LOW
            )
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(channel)
        }

        val notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
                .setContentTitle("SHAR-ING")
                .setContentText("Compartiendo pantalla con tu Mac")
                .setSmallIcon(android.R.drawable.ic_menu_view)
                .setOngoing(true)
                .build()
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
                .setContentTitle("SHAR-ING")
                .setContentText("Compartiendo pantalla con tu Mac")
                .setSmallIcon(android.R.drawable.ic_menu_view)
                .setOngoing(true)
                .build()
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun createConfiguredImageReader(): ImageReader {
        val reader = ImageReader.newInstance(
            captureWidth,
            captureHeight,
            PixelFormat.RGBA_8888,
            4
        )
        reader.setOnImageAvailableListener({ r ->
            // ALWAYS acquire and close immediately so SurfaceFlinger never stalls at 90/120Hz.
            val image = try {
                r.acquireLatestImage()
            } catch (_: Exception) {
                null
            } ?: return@setOnImageAvailableListener

            val bitmap = try {
                imageToBitmap(image)
            } catch (_: Exception) {
                null
            } finally {
                image.close()
            }

            if (bitmap == null) return@setOnImageAvailableListener

            val now = SystemClock.elapsedRealtime()
            val elapsed = now - lastFrameAtMs
            if (elapsed >= targetIntervalMs) {
                pendingBitmap?.recycle()
                pendingBitmap = null
                encodeAndSendBitmap(bitmap)
            } else {
                // Keep only the latest settled frame for trailing-edge delivery.
                pendingBitmap?.recycle()
                pendingBitmap = bitmap
                if (!pendingFlushScheduled) {
                    pendingFlushScheduled = true
                    val delay = (targetIntervalMs - elapsed).coerceAtLeast(10L)
                    captureHandler?.postDelayed(flushPendingBitmapRunnable, delay)
                }
            }
        }, captureHandler)
        return reader
    }

    private fun imageToBitmap(image: Image): Bitmap {
        val plane = image.planes[0]
        val buffer = plane.buffer
        val pixelStride = plane.pixelStride
        val rowStride = plane.rowStride
        val rowPadding = rowStride - pixelStride * captureWidth
        val bitmapWidth = captureWidth + rowPadding / pixelStride

        val padded = Bitmap.createBitmap(
            bitmapWidth,
            captureHeight,
            Bitmap.Config.ARGB_8888
        )
        padded.copyPixelsFromBuffer(buffer)

        return if (bitmapWidth != captureWidth) {
            Bitmap.createBitmap(padded, 0, 0, captureWidth, captureHeight).also {
                padded.recycle()
            }
        } else {
            padded
        }
    }

    private fun encodeAndSendBitmap(bitmap: Bitmap) {
        try {
            lastFrameAtMs = SystemClock.elapsedRealtime()
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, jpegQuality, out)
            onFrameCaptured?.invoke(out.toByteArray())
        } catch (_: Exception) {
        } finally {
            bitmap.recycle()
        }
    }

    private fun reattachSurface() {
        val handler = captureHandler ?: return
        handler.post {
            val vd = virtualDisplay ?: return@post
            try {
                val oldReader = imageReader
                val newReader = createConfiguredImageReader()
                imageReader = newReader
                lastFrameAtMs = 0L
                vd.surface = newReader.surface
                oldReader?.close()
            } catch (e: Exception) {
                Log.w("SHAR-ING", "reattachSurface failed: ${e.message}")
            }
        }
    }

    private fun registerScreenStateReceiver() {
        unregisterScreenStateReceiver()
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                when (intent?.action) {
                    Intent.ACTION_SCREEN_ON, Intent.ACTION_USER_PRESENT -> {
                        captureHandler?.postDelayed({ reattachSurface() }, 250L)
                    }
                }
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(receiver, filter)
        }
        screenStateReceiver = receiver
    }

    private fun unregisterScreenStateReceiver() {
        screenStateReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: Exception) {
            }
        }
        screenStateReceiver = null
    }

    private fun startProjection(resultCode: Int, data: Intent, maxWidth: Int) {
        stopCapture()

        val dm = resources.displayMetrics
        val scale = maxWidth.toFloat() / dm.widthPixels.toFloat().coerceAtLeast(1f)
        captureWidth = maxWidth and 0xFFFFFFFE.toInt()
        captureHeight = (dm.heightPixels * scale).toInt().coerceAtLeast(240) and 0xFFFFFFFE.toInt()

        val mgr = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val projection = mgr.getMediaProjection(resultCode, data) ?: run {
            stopSelf()
            return
        }
        mediaProjection = projection

        captureThread = HandlerThread("shar-ing-capture").apply { start() }
        captureHandler = Handler(captureThread!!.looper)

        projection.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                Log.i("SHAR-ING", "MediaProjection stopped by system")
                stopCapture()
                stopSelf()
                onCaptureStopped?.invoke()
            }

            override fun onCapturedContentVisibilityChanged(isVisible: Boolean) {
                Log.i("SHAR-ING", "Captured content visibility: $isVisible")
                if (isVisible) {
                    reattachSurface()
                }
            }
        }, captureHandler)

        val reader = createConfiguredImageReader()
        imageReader = reader
        virtualDisplay = projection.createVirtualDisplay(
            "SHAR-ING-Mirror",
            captureWidth,
            captureHeight,
            dm.densityDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            reader.surface,
            null,
            captureHandler
        )

        registerScreenStateReceiver()
        activeInstance = this
    }

    fun setAudioStreaming(enabled: Boolean) {
        if (!enabled) {
            stopAudioCapture()
            return
        }
        if (audioRunning.get()) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        val projection = mediaProjection ?: return
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO)
            != PackageManager.PERMISSION_GRANTED
        ) {
            Log.w("SHAR-ING", "RECORD_AUDIO permission not granted; skipping internal audio capture")
            return
        }

        try {
            val config = AudioPlaybackCaptureConfiguration.Builder(projection)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                .build()

            val sampleRate = 48000
            val channelMask = AudioFormat.CHANNEL_IN_MONO
            val encoding = AudioFormat.ENCODING_PCM_16BIT
            val minBuf = AudioRecord.getMinBufferSize(sampleRate, channelMask, encoding)
                .coerceAtLeast(3840)

            val record = AudioRecord.Builder()
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(encoding)
                        .setSampleRate(sampleRate)
                        .setChannelMask(channelMask)
                        .build()
                )
                .setBufferSizeInBytes(minBuf * 2)
                .setAudioPlaybackCaptureConfig(config)
                .build()

            audioRecord = record
            audioRunning.set(true)
            record.startRecording()
            muteLocalSpeaker()

            audioThread = Thread {
                val chunk = ByteArray(1920) // 20ms of 48kHz 16-bit mono PCM
                while (audioRunning.get()) {
                    val read = try {
                        record.read(chunk, 0, chunk.size)
                    } catch (_: Exception) {
                        -1
                    }
                    if (read > 0) {
                        onAudioCaptured?.invoke(chunk.copyOf(read))
                    } else if (read < 0) {
                        break
                    }
                }
            }.apply {
                name = "shar-ing-audio"
                start()
            }
        } catch (e: Exception) {
            Log.w("SHAR-ING", "Failed to start AudioPlaybackCapture: ${e.message}")
            stopAudioCapture()
        }
    }

    private fun muteLocalSpeaker() {
        restoreLocalSpeaker()
        // Attach a -100 dB DynamicsProcessing effect to global output session 0.
        // This silences the physical phone speaker while keeping STREAM_MUSIC active
        // so AudioPlaybackCapture continues receiving full-volume audio for the Mac.
        try {
            val dpConfig = DynamicsProcessing.Config.Builder(
                DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                2,
                false,
                0,
                false,
                0,
                false,
                0,
                false
            ).build()
            val dp = DynamicsProcessing(0, 0, dpConfig)
            dp.setInputGainAllChannelsTo(-100f)
            dp.enabled = true
            speakerMuteEffect = dp
            Log.i("SHAR-ING", "Phone speaker muted via DynamicsProcessing while streaming to Mac")
            return
        } catch (e: Exception) {
            Log.w("SHAR-ING", "DynamicsProcessing session-0 mute unavailable: ${e.message}")
        }

        // Fallback: lower media volume to minimum non-zero step (1) so capture stays active.
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val current = am.getStreamVolume(AudioManager.STREAM_MUSIC)
            if (current > 1) {
                previousMusicVolume = current
                am.setStreamVolume(AudioManager.STREAM_MUSIC, 1, 0)
            }
        } catch (e: Exception) {
            Log.w("SHAR-ING", "Fallback media volume reduction failed: ${e.message}")
        }
    }

    private fun restoreLocalSpeaker() {
        speakerMuteEffect?.let { dp ->
            try {
                dp.enabled = false
                dp.release()
            } catch (_: Exception) {
            }
        }
        speakerMuteEffect = null

        previousMusicVolume?.let { prev ->
            try {
                val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                am.setStreamVolume(AudioManager.STREAM_MUSIC, prev, 0)
            } catch (_: Exception) {
            }
        }
        previousMusicVolume = null
    }

    private fun stopAudioCapture() {
        audioRunning.set(false)
        restoreLocalSpeaker()
        try {
            audioRecord?.stop()
        } catch (_: Exception) {
        }
        try {
            audioRecord?.release()
        } catch (_: Exception) {
        }
        audioRecord = null
        audioThread = null
    }

    private fun stopCapture() {
        if (activeInstance === this) {
            activeInstance = null
        }
        stopAudioCapture()
        RemoteControlAccessibilityService.instance?.setScreenDim(false)
        unregisterScreenStateReceiver()
        pendingFlushScheduled = false
        captureHandler?.removeCallbacks(flushPendingBitmapRunnable)
        pendingBitmap?.recycle()
        pendingBitmap = null

        try {
            virtualDisplay?.release()
        } catch (_: Exception) {
        }
        virtualDisplay = null

        try {
            imageReader?.close()
        } catch (_: Exception) {
        }
        imageReader = null

        try {
            mediaProjection?.stop()
        } catch (_: Exception) {
        }
        mediaProjection = null

        try {
            captureThread?.quitSafely()
        } catch (_: Exception) {
        }
        captureThread = null
        captureHandler = null
    }

    override fun onDestroy() {
        stopCapture()
        super.onDestroy()
    }

    companion object {
        const val ACTION_START = "dev.sharing.shar_ing.ACTION_START_CAPTURE"
        const val ACTION_STOP = "dev.sharing.shar_ing.ACTION_STOP_CAPTURE"
        const val EXTRA_RESULT_CODE = "result_code"
        const val EXTRA_RESULT_DATA = "result_data"
        const val EXTRA_MAX_WIDTH = "max_width"
        const val EXTRA_FPS = "fps"
        const val EXTRA_QUALITY = "quality"
        private const val NOTIFICATION_ID = 49152

        @Volatile
        var onFrameCaptured: ((ByteArray) -> Unit)? = null

        @Volatile
        var onAudioCaptured: ((ByteArray) -> Unit)? = null

        @Volatile
        var onCaptureStopped: (() -> Unit)? = null

        @Volatile
        private var activeInstance: ScreenCaptureService? = null

        fun setAudioEnabled(enabled: Boolean) {
            activeInstance?.setAudioStreaming(enabled)
        }
    }
}
