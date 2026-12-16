package com.example.tvremote

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val networkChannelName = "tvremote/network"
    private val sensorMethodsName = "tvremote/sensors"
    private val gyroEventsName = "tvremote/gyroscope"
    private val audioMethodsName = "tvremote/audio"
    private val voiceEventsName = "tvremote/voice"
    private val systemMethodsName = "tvremote/system"
    private val micRequestCode = 4731
    private val mainHandler = Handler(Looper.getMainLooper())

    private var multicastLock: WifiManager.MulticastLock? = null
    private var gyroSink: EventChannel.EventSink? = null
    private var gyroListener: SensorEventListener? = null
    private var voiceSink: EventChannel.EventSink? = null
    private var audioRecord: AudioRecord? = null
    private var captureThread: Thread? = null
    @Volatile private var capturing = false
    private var pendingMicResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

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
                        result.success(null)
                    }
                    "releaseMulticastLock" -> {
                        multicastLock?.let { if (it.isHeld) it.release() }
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
        if (requestCode != micRequestCode) return
        val granted =
            grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingMicResult?.success(granted)
        pendingMicResult = null
    }

    private fun startCapture(): Boolean {
        if (!hasMicPermission()) return false
        if (capturing) return true

        val minBuffer = AudioRecord.getMinBufferSize(
            8000,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBuffer <= 0) return false
        val sources = intArrayOf(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            MediaRecorder.AudioSource.MIC,
        )
        var recorder: AudioRecord? = null
        for (source in sources) {
            val candidate = try {
                AudioRecord(
                    source,
                    8000,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    maxOf(minBuffer, 8192),
                )
            } catch (_: Exception) {
                null
            }
            if (candidate != null &&
                candidate.state == AudioRecord.STATE_INITIALIZED
            ) {
                recorder = candidate
                break
            }
            candidate?.release()
        }
        val activeRecorder = recorder ?: return false
        try {
            activeRecorder.startRecording()
        } catch (_: Exception) {
            activeRecorder.release()
            return false
        }

        audioRecord = activeRecorder
        capturing = true
        captureThread = Thread {
            val buffer = ByteArray(2048)
            while (capturing) {
                val read = try {
                    activeRecorder.read(buffer, 0, buffer.size)
                } catch (_: Exception) {
                    -1
                }
                if (read > 0) {
                    val chunk = buffer.copyOf(read)
                    mainHandler.post { if (capturing) voiceSink?.success(chunk) }
                } else if (read < 0) {
                    break
                }
            }
        }.also { it.start() }
        return true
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
        stopCapture()
        stopGyroscope()
        multicastLock?.let { if (it.isHeld) it.release() }
        multicastLock = null
        super.onDestroy()
    }
}
