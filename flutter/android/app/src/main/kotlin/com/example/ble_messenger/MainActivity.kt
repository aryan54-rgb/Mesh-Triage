package com.example.ble_messenger

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity() {
    private var peripheral: BlePeripheral? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val bridge = BlePeripheral(this)
        peripheral = bridge
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ble_messenger/peripheral").setMethodCallHandler(bridge)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "ble_messenger/peripheral_events").setStreamHandler(bridge)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == BlePeripheral.PERMISSION_REQUEST) peripheral?.onPermissionsResult()
    }

    override fun onDestroy() {
        peripheral?.dispose()
        peripheral = null
        super.onDestroy()
    }
}
