package com.blemessenger.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var bleManager: BleManager? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bleManager = BleManager(this, flutterEngine.dartExecutor.binaryMessenger)
        bleManager?.setup()
    }

    override fun onDestroy() {
        bleManager?.destroy()
        super.onDestroy()
    }
}
