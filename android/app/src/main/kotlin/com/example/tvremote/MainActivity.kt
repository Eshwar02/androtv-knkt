package com.example.tvremote

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val networkChannelName = "tvremote/network"
    private val sensorMethodsName = "tvremote/sensors"
    private val gyroEventsName = "tvremote/gyroscope"
    private var multicastLock: WifiManager.MulticastLock? = null
    private var gyroSink: EventChannel.EventSink? = null
    private var gyroListener: SensorEventListener? = null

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

    override fun onResume() {
        super.onResume()
        if (gyroSink != null) startGyroscope()
    }

    override fun onPause() {
        stopGyroscope()
        super.onPause()
    }

    override fun onDestroy() {
        stopGyroscope()
        multicastLock?.let { if (it.isHeld) it.release() }
        multicastLock = null
        super.onDestroy()
    }
}
