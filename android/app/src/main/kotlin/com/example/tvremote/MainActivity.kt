package com.example.tvremote

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.OpenableColumns
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.view.WindowManager
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private var sharedMediaCache: File? = null

        @Synchronized
        private fun sharedMediaDirectory(cacheDir: File): File =
            sharedMediaCache ?: File(cacheDir, "shared_cast_media").apply {
                // Files from a previous process are no longer served by Cast.
                deleteRecursively()
                mkdirs()
                sharedMediaCache = this
            }
    }

    private val networkChannelName = "tvremote/network"
    private val sensorMethodsName = "tvremote/sensors"
    private val gyroEventsName = "tvremote/gyroscope"
    private val audioMethodsName = "tvremote/audio"
    private val voiceEventsName = "tvremote/voice"
    private val systemMethodsName = "tvremote/system"
    private val castMethodsName = "tvremote/cast"
    private val notificationMethodsName = "tvremote/notifications"
    private val micRequestCode = 4731
    private val pickMediaRequestCode = 4732
    private val notificationRequestCode = 4733
    private val mainHandler = Handler(Looper.getMainLooper())

    private var multicastLock: WifiManager.MulticastLock? = null
    private var multicastUsers = 0
    private var gyroSink: EventChannel.EventSink? = null
    private var gyroListener: SensorEventListener? = null
    private var voiceSink: EventChannel.EventSink? = null
    private var audioRecord: AudioRecord? = null
    private var captureThread: Thread? = null
    @Volatile private var capturing = false
    private val tapVibrator: Vibrator? by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    }
    private var pendingMicResult: MethodChannel.Result? = null
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingNotificationResult: MethodChannel.Result? = null
    private var castChannel: MethodChannel? = null
    private var sharedMediaListenerReady = false
    private var pendingSharedMedia: Map<String, String>? = null
    private var sharedMediaRequest = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        receiveSharedMedia(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receiveSharedMedia(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        val notificationChannel = MethodChannel(messenger, notificationMethodsName)
        TvRemoteNotificationBridge.methodChannel = notificationChannel
        notificationChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermission" -> requestNotificationPermission(result)
                "start" -> {
                    val extras = call.arguments as? Map<*, *>
                    val intent = Intent(this, TvRemoteNotificationService::class.java).apply {
                        action = TvRemoteNotificationService.ACTION_UPDATE
                        putExtra(
                            TvRemoteNotificationService.EXTRA_NAME,
                            extras?.get("name") as? String ?: "TV remote",
                        )
                        putExtra(
                            TvRemoteNotificationService.EXTRA_CONNECTED,
                            extras?.get("connected") as? Boolean ?: false,
                        )
                        val power = extras?.get("power") as? Boolean
                        putExtra(TvRemoteNotificationService.EXTRA_POWER_KNOWN, power != null)
                        power?.let { putExtra(TvRemoteNotificationService.EXTRA_POWER, it) }
                        val muted = extras?.get("muted") as? Boolean
                        putExtra(TvRemoteNotificationService.EXTRA_MUTED_KNOWN, muted != null)
                        muted?.let { putExtra(TvRemoteNotificationService.EXTRA_MUTED, it) }
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("NOTIFICATION_SERVICE", error.message, null)
                    }
                }
                "update" -> {
                    val extras = call.arguments as? Map<*, *>
                    val intent = Intent(this, TvRemoteNotificationService::class.java).apply {
                        action = TvRemoteNotificationService.ACTION_UPDATE
                        extras?.get("name")?.let {
                            putExtra(TvRemoteNotificationService.EXTRA_NAME, it as? String)
                        }
                        extras?.get("connected")?.let {
                            putExtra(TvRemoteNotificationService.EXTRA_CONNECTED, it as? Boolean ?: false)
                        }
                        if (extras?.containsKey("power") == true) {
                            val power = extras["power"] as? Boolean
                            putExtra(TvRemoteNotificationService.EXTRA_POWER_KNOWN, power != null)
                            power?.let {
                                putExtra(TvRemoteNotificationService.EXTRA_POWER, it)
                            }
                        }
                        if (extras?.containsKey("muted") == true) {
                            val muted = extras["muted"] as? Boolean
                            putExtra(TvRemoteNotificationService.EXTRA_MUTED_KNOWN, muted != null)
                            muted?.let {
                                putExtra(TvRemoteNotificationService.EXTRA_MUTED, it)
                            }
                        }
                    }
                    try {
                        startService(intent)
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("NOTIFICATION_SERVICE", error.message, null)
                    }
                }
                "stop" -> {
                    stopService(Intent(this, TvRemoteNotificationService::class.java))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, networkChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "acquireMulticastLock" -> {
                        val wifiManager =
                            applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                        val lock = multicastLock ?: wifiManager
                            .createMulticastLock("tvremote-mdns")
                            .apply { setReferenceCounted(false) }
                            .also { multicastLock = it }
                        if (!lock.isHeld) lock.acquire()
                        multicastUsers++
                        result.success(null)
                    }
                    "releaseMulticastLock" -> {
                        if (multicastUsers > 0) multicastUsers--
                        if (multicastUsers == 0) {
                            multicastLock?.let { if (it.isHeld) it.release() }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(messenger, sensorMethodsName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasGyroscope" -> {
                        val manager =
                            getSystemService(Context.SENSOR_SERVICE) as SensorManager
                        result.success(
                            manager.getDefaultSensor(Sensor.TYPE_GYROSCOPE) != null
                        )
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(messenger, gyroEventsName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    gyroSink = events
                    if (!startGyroscope()) {
                        gyroSink = null
                        events.error("NO_GYROSCOPE", "Gyroscope unavailable.", null)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    stopGyroscope()
                    gyroSink = null
                }
            })

        MethodChannel(messenger, audioMethodsName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasMicrophone" -> result.success(
                        packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE)
                    )
                    "requestMicPermission" -> requestMicPermission(result)
                    "startCapture" -> result.success(startCapture())
                    "stopCapture" -> {
                        stopCapture()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(messenger, voiceEventsName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    voiceSink = events
                }

                override fun onCancel(arguments: Any?) {
                    stopCapture()
                    voiceSink = null
                }
            })

        MethodChannel(messenger, systemMethodsName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "tapHaptic" -> {
                        playTapHaptic()
                        result.success(null)
                    }
                    "setKeepScreenOn" -> {
                        val enabled = call.arguments as? Boolean ?: false
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        castChannel = MethodChannel(messenger, castMethodsName).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickMedia" -> pickMedia(result)
                    "listenForSharedMedia" -> {
                        sharedMediaListenerReady = true
                        result.success(null)
                        sendPendingSharedMedia()
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun sendPendingSharedMedia() {
        val channel = castChannel ?: return
        val payload = pendingSharedMedia ?: return
        if (!sharedMediaListenerReady) return
        pendingSharedMedia = null
        channel.invokeMethod("sharedMedia", payload)
    }

    private fun publishSharedMedia(payload: Map<String, String>) {
        pendingSharedMedia = payload + ("request" to sharedMediaRequest.toString())
        sendPendingSharedMedia()
    }

    @Suppress("DEPRECATION")
    private fun receiveSharedMedia(intent: Intent) {
        if (intent.action != Intent.ACTION_SEND) return
        val request = ++sharedMediaRequest
        val uri = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            } ?: intent.clipData?.takeIf { it.itemCount == 1 }?.getItemAt(0)?.uri
        } catch (_: RuntimeException) {
            null
        }
        val mime = intent.type
        if (uri?.scheme != "content" || mime == null || !isCastMediaType(mime)) {
            publishSharedMedia(mapOf("error" to "Share a photo, video, or audio file."))
            return
        }

        publishSharedMedia(mapOf("loading" to "true"))
        Thread {
            val payload = try {
                copyCastMedia(uri, sharedMediaDirectory(cacheDir), mime)
            } catch (_: Exception) {
                mapOf("error" to "Could not open the shared media. Try sharing it again.")
            }
            runOnUiThread {
                if (request == sharedMediaRequest && !isDestroyed) {
                    publishSharedMedia(payload)
                } else {
                    payload["path"]?.let { File(it).delete() }
                }
            }
        }.start()
    }

    private fun isCastMediaType(mime: String): Boolean =
        mime.startsWith("image/") || mime.startsWith("video/") || mime.startsWith("audio/")

    private fun copyCastMedia(uri: Uri, directory: File, sharedMime: String? = null): Map<String, String> {
        val resolver = contentResolver
        val displayName = resolver.query(
            uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null,
        )?.use { cursor ->
            val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (index >= 0 && cursor.moveToFirst()) cursor.getString(index) else null
        } ?: "media"
        val resolvedMime = resolver.getType(uri)
        val mime = if (resolvedMime.isNullOrBlank() || resolvedMime == "application/octet-stream") {
            sharedMime ?: "application/octet-stream"
        } else {
            resolvedMime
        }
        require(sharedMime == null || isCastMediaType(mime))
        val safeName = displayName.replace(Regex("[^A-Za-z0-9._-]"), "_").takeLast(120)
        val file = File.createTempFile("cast_", "_$safeName", directory)
        try {
            val input = resolver.openInputStream(uri) ?: error("Unable to open the selected media.")
            input.use { source ->
                file.outputStream().use { target -> source.copyTo(target) }
            }
        } catch (error: Exception) {
            file.delete()
            throw error
        }
        return mapOf(
            "path" to file.absolutePath,
            "name" to displayName,
            "mime" to if (mime.endsWith("/*")) "application/octet-stream" else mime,
        )
    }

    private fun pickMedia(result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            result.error("BUSY", "A media picker is already open.", null)
            return
        }
        pendingPickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            startActivityForResult(intent, pickMediaRequestCode)
        } catch (error: Exception) {
            pendingPickResult = null
            result.error(
                "PICK_FAILED",
                error.message ?: "Could not open the file picker.",
                null,
            )
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickMediaRequestCode) return
        val result = pendingPickResult ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pendingPickResult = null
            result.success(null)
            return
        }
        Thread {
            try {
                val directory = File(cacheDir, "cast_media").apply { mkdirs() }
                directory.listFiles()?.forEach { it.delete() }
                val payload = copyCastMedia(uri, directory)
                runOnUiThread {
                    if (pendingPickResult === result) {
                        pendingPickResult = null
                        result.success(payload)
                    }
                }
            } catch (error: Exception) {
                runOnUiThread {
                    if (pendingPickResult === result) {
                        pendingPickResult = null
                        result.error(
                            "PICK_FAILED",
                            error.message ?: "Could not read the selected media.",
                            null,
                        )
                    }
                }
            }
        }.start()
    }

    @Suppress("DEPRECATION")
    private fun playTapHaptic() {
        if (Settings.System.getInt(contentResolver, Settings.System.HAPTIC_FEEDBACK_ENABLED, 1) == 0) return
        val vibrator = tapVibrator ?: return
        if (!vibrator.hasVibrator()) return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val effect = VibrationEffect.createOneShot(
                18L,
                if (vibrator.hasAmplitudeControl()) 85 else VibrationEffect.DEFAULT_AMPLITUDE,
            )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                vibrator.vibrate(
                    effect,
                    VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH),
                )
            } else {
                vibrator.vibrate(effect)
            }
        } else {
            vibrator.vibrate(18L)
        }
    }

    private fun hasMicPermission(): Boolean =
        Build.VERSION.SDK_INT < 23 ||
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestMicPermission(result: MethodChannel.Result) {
        if (hasMicPermission()) {
            result.success(true)
            return
        }
        if (Build.VERSION.SDK_INT < 23) {
            result.success(false)
            return
        }
        if (pendingMicResult != null) {
            result.error("BUSY", "A microphone permission request is pending.", null)
            return
        }
        pendingMicResult = result
        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), micRequestCode)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == notificationRequestCode) {
            val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            pendingNotificationResult?.success(granted)
            pendingNotificationResult = null
            return
        }
        if (requestCode != micRequestCode) return
        val granted =
            grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingMicResult?.success(granted)
        pendingMicResult = null
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (pendingNotificationResult != null) {
            result.error("BUSY", "A notification permission request is pending.", null)
            return
        }
        pendingNotificationResult = result
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            notificationRequestCode,
        )
    }

    private fun startCapture(): Boolean {
        if (!hasMicPermission()) return false
        if (capturing) return true

        val sources = intArrayOf(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            MediaRecorder.AudioSource.MIC,
        )
        // Keep the TV stream at 8 kHz even when the phone only records at 16 kHz.
        for (rate in intArrayOf(8000, 16000)) {
            val minBuffer = AudioRecord.getMinBufferSize(
                rate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
            )
            if (minBuffer <= 0) continue
            for (source in sources) {
                val recorder = try {
                    AudioRecord(
                        source,
                        rate,
                        AudioFormat.CHANNEL_IN_MONO,
                        AudioFormat.ENCODING_PCM_16BIT,
                        maxOf(minBuffer, 8192),
                    )
                } catch (_: Exception) {
                    continue
                }
                val started = try {
                    if (recorder.state != AudioRecord.STATE_INITIALIZED) {
                        false
                    } else {
                        recorder.startRecording()
                        recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING
                    }
                } catch (_: Exception) {
                    false
                }
                if (!started) {
                    recorder.release()
                    continue
                }
                captureAudio(recorder, rate)
                return true
            }
        }
        return false
    }

    private fun captureAudio(recorder: AudioRecord, rate: Int) {
        audioRecord = recorder
        capturing = true
        captureThread = Thread {
            val stride = rate / 8000
            val samples = ShortArray(1024 * stride)
            var pending: Int? = null
            while (capturing) {
                val read = try {
                    recorder.read(samples, 0, samples.size)
                } catch (_: Exception) {
                    AudioRecord.ERROR_INVALID_OPERATION
                }
                if (read < 0) {
                    mainHandler.post {
                        if (audioRecord === recorder) {
                            stopCapture()
                            voiceSink?.error("MIC_CAPTURE", "Phone microphone stopped recording.", null)
                        }
                    }
                    break
                }
                if (read == 0) continue
                val output = ByteArray((read + 1) * 2)
                var written = 0
                for (i in 0 until read) {
                    var value = samples[i].toInt()
                    if (stride == 2) {
                        val previous = pending
                        if (previous == null) {
                            pending = value
                            continue
                        }
                        value = (previous + value) / 2
                        pending = null
                    }
                    output[written++] = value.toByte()
                    output[written++] = (value shr 8).toByte()
                }
                if (written > 0) {
                    val pcm = output.copyOf(written)
                    mainHandler.post {
                        if (audioRecord === recorder) voiceSink?.success(pcm)
                    }
                }
            }
        }.also { it.start() }
    }

    private fun stopCapture() {
        capturing = false
        val recorder = audioRecord
        audioRecord = null
        try {
            recorder?.stop()
        } catch (_: Exception) {
            // Recorder may not have started successfully.
        }
        try {
            captureThread?.join(250)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        recorder?.release()
        captureThread = null
    }

    private fun startGyroscope(): Boolean {
        if (gyroListener != null) return true
        val manager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val sensor = manager.getDefaultSensor(Sensor.TYPE_GYROSCOPE) ?: return false
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                gyroSink?.success(
                    mapOf(
                        "x" to event.values[0],
                        "y" to event.values[1],
                        "z" to event.values[2],
                    )
                )
            }

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
        }
        gyroListener = listener
        manager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_GAME)
        return true
    }

    private fun stopGyroscope() {
        val listener = gyroListener ?: return
        (getSystemService(Context.SENSOR_SERVICE) as SensorManager)
            .unregisterListener(listener)
        gyroListener = null
    }

    override fun onPause() {
        stopCapture()
        stopGyroscope()
        super.onPause()
    }

    override fun onDestroy() {
        if (isFinishing) {
            stopService(Intent(this, TvRemoteNotificationService::class.java))
        }
        pendingPickResult?.success(null)
        pendingPickResult = null
        stopCapture()
        stopGyroscope()
        multicastLock?.let { if (it.isHeld) it.release() }
        multicastLock = null
        multicastUsers = 0
        super.onDestroy()
    }
}
