package com.blemessenger.app

import android.Manifest
import android.app.Activity
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.ParcelUuid
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.*
import java.util.UUID

/**
 * Native Android BLE Manager — handles all Bluetooth Low Energy operations.
 *
 * Dual-role design: every phone runs BOTH a GATT Server (to receive messages)
 * AND a GATT Client (to send messages to a connected peer).
 *
 * Communication with Flutter via:
 *   - MethodChannel: commands from Dart (startScan, connect, sendPacket, etc.)
 *   - EventChannel: streams to Dart (scan results, incoming messages, connection state)
 */
class BleManager(
    private val activity: Activity,
    private val messenger: BinaryMessenger
) {
    companion object {
        private const val TAG = "BleManager"
        private const val PERMISSION_REQUEST_CODE = 1001

        val SERVICE_UUID: UUID = UUID.fromString("12345678-1234-1234-1234-1234567890ab")
        val CHARACTERISTIC_UUID: UUID = UUID.fromString("87654321-4321-4321-4321-ba0987654321")
        val CCCD_UUID: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
    }

    // ─── Bluetooth Core ────────────────────────────────────────────
    private val bluetoothManager = activity.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
    private val bluetoothAdapter: BluetoothAdapter? = bluetoothManager.adapter
    private var bleScanner: BluetoothLeScanner? = null
    private var bleAdvertiser: BluetoothLeAdvertiser? = null
    private var gattServer: BluetoothGattServer? = null
    private var gattClient: BluetoothGatt? = null
    private var writeCharacteristic: BluetoothGattCharacteristic? = null

    private val connectedCentrals = mutableSetOf<BluetoothDevice>()

    // ─── Channels ──────────────────────────────────────────────────
    private val methodChannel = MethodChannel(messenger, "com.blemessenger/ble")
    private val scanEventChannel = EventChannel(messenger, "com.blemessenger/ble/scan")
    private val messageEventChannel = EventChannel(messenger, "com.blemessenger/ble/messages")
    private val connectionEventChannel = EventChannel(messenger, "com.blemessenger/ble/connection")

    private var scanEventSink: EventChannel.EventSink? = null
    private var messageEventSink: EventChannel.EventSink? = null
    private var connectionEventSink: EventChannel.EventSink? = null

    // ─── Setup ─────────────────────────────────────────────────────

    fun setup() {
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermissions" -> {
                    requestPermissions()
                    result.success(true)
                }
                "startServer" -> {
                    startGattServer()
                    startAdvertising()
                    result.success(true)
                }
                "stopServer" -> {
                    stopAdvertising()
                    stopGattServer()
                    result.success(true)
                }
                "startScan" -> {
                    startScan()
                    result.success(true)
                }
                "stopScan" -> {
                    stopScan()
                    result.success(true)
                }
                "connect" -> {
                    val address = call.argument<String>("address")
                    if (address != null) {
                        connectToDevice(address, result)
                    } else {
                        result.error("INVALID_ARG", "Missing address", null)
                    }
                }
                "disconnect" -> {
                    disconnectClient()
                    result.success(true)
                }
                "sendPacket" -> {
                    val data = call.argument<ByteArray>("data")
                    if (data != null) {
                        val sent = sendPacket(data)
                        result.success(sent)
                    } else {
                        result.error("INVALID_ARG", "Missing data", null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        scanEventChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                scanEventSink = events
            }
            override fun onCancel(arguments: Any?) {
                scanEventSink = null
            }
        })

        messageEventChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                messageEventSink = events
            }
            override fun onCancel(arguments: Any?) {
                messageEventSink = null
            }
        })

        connectionEventChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                connectionEventSink = events
            }
            override fun onCancel(arguments: Any?) {
                connectionEventSink = null
            }
        })
    }

    // ─── Permissions ───────────────────────────────────────────────

    private fun requestPermissions() {
        val perms = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            perms.add(Manifest.permission.BLUETOOTH_SCAN)
            perms.add(Manifest.permission.BLUETOOTH_CONNECT)
            perms.add(Manifest.permission.BLUETOOTH_ADVERTISE)
        }
        perms.add(Manifest.permission.ACCESS_FINE_LOCATION)

        val needed = perms.filter {
            ContextCompat.checkSelfPermission(activity, it) != PackageManager.PERMISSION_GRANTED
        }
        if (needed.isNotEmpty()) {
            ActivityCompat.requestPermissions(activity, needed.toTypedArray(), PERMISSION_REQUEST_CODE)
        }
    }

    private fun hasPermission(permission: String): Boolean {
        return ContextCompat.checkSelfPermission(activity, permission) == PackageManager.PERMISSION_GRANTED
    }

    private fun hasBlePermissions(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return hasPermission(Manifest.permission.BLUETOOTH_SCAN) &&
                   hasPermission(Manifest.permission.BLUETOOTH_CONNECT) &&
                   hasPermission(Manifest.permission.BLUETOOTH_ADVERTISE)
        }
        return hasPermission(Manifest.permission.ACCESS_FINE_LOCATION)
    }

    // ─── BLE Scanning (Client discovers nearby servers) ────────────

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val device = result.device
            val name = try { device.name } catch (e: SecurityException) { null }
            Log.d(TAG, "Scan found: ${name ?: "Unknown"} [${device.address}] rssi=${result.rssi}")

            activity.runOnUiThread {
                scanEventSink?.success(mapOf(
                    "name" to (name ?: "Unknown"),
                    "address" to device.address,
                    "rssi" to result.rssi
                ))
            }
        }

        override fun onScanFailed(errorCode: Int) {
            Log.e(TAG, "Scan failed with error: $errorCode")
        }
    }

    private fun startScan() {
        if (!hasBlePermissions()) {
            Log.w(TAG, "Missing BLE permissions for scanning")
            return
        }
        try {
            bleScanner = bluetoothAdapter?.bluetoothLeScanner
            val filter = ScanFilter.Builder()
                .setServiceUuid(ParcelUuid(SERVICE_UUID))
                .build()
            val settings = ScanSettings.Builder()
                .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
                .build()
            bleScanner?.startScan(listOf(filter), settings, scanCallback)
            Log.d(TAG, "BLE scan started")
        } catch (e: SecurityException) {
            Log.e(TAG, "SecurityException starting scan", e)
        }
    }

    private fun stopScan() {
        try {
            bleScanner?.stopScan(scanCallback)
            Log.d(TAG, "BLE scan stopped")
        } catch (e: SecurityException) {
            Log.e(TAG, "SecurityException stopping scan", e)
        }
    }

    // ─── BLE Advertising (Server advertises its presence) ──────────

    private var advertiseCallback: AdvertiseCallback? = null

    private fun startAdvertising() {
        if (!hasBlePermissions()) {
            Log.w(TAG, "Missing BLE permissions for advertising")
            return
        }
        try {
            bleAdvertiser = bluetoothAdapter?.bluetoothLeAdvertiser
            if (bleAdvertiser == null) {
                Log.e(TAG, "BLE Advertiser not available on this device")
                return
            }

            val settings = AdvertiseSettings.Builder()
                .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
                .setConnectable(true)
                .setTimeout(0)
                .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
                .build()

            val data = AdvertiseData.Builder()
                .setIncludeDeviceName(true)
                .addServiceUuid(ParcelUuid(SERVICE_UUID))
                .build()

            advertiseCallback = object : AdvertiseCallback() {
                override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
                    Log.d(TAG, "BLE advertising started")
                }
                override fun onStartFailure(errorCode: Int) {
                    Log.e(TAG, "BLE advertising failed: $errorCode")
                }
            }

            bleAdvertiser?.startAdvertising(settings, data, advertiseCallback)
        } catch (e: SecurityException) {
            Log.e(TAG, "SecurityException starting advertising", e)
        }
    }

    private fun stopAdvertising() {
        try {
            advertiseCallback?.let { bleAdvertiser?.stopAdvertising(it) }
            Log.d(TAG, "BLE advertising stopped")
        } catch (e: SecurityException) {
            Log.e(TAG, "SecurityException stopping advertising", e)
        }
    }

    // ─── GATT Server (receives messages from connected clients) ────

    private val gattServerCallback = object : BluetoothGattServerCallback() {

        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, newState: Int) {
            val state = if (newState == BluetoothProfile.STATE_CONNECTED) "connected" else "disconnected"
            val name = try { device.name } catch (e: SecurityException) { null }
            Log.d(TAG, "GATT Server: $state — ${name ?: device.address}")

            if (newState == BluetoothProfile.STATE_CONNECTED) {
                connectedCentrals.add(device)
            } else {
                connectedCentrals.remove(device)
            }

            activity.runOnUiThread {
                connectionEventSink?.success(mapOf(
                    "state" to state,
                    "address" to device.address,
                    "name" to (name ?: "Unknown")
                ))
            }
        }

        override fun onCharacteristicWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray?
        ) {
            Log.d(TAG, "GATT Server: received write of ${value?.size ?: 0} bytes from ${device.address}")

            if (characteristic.uuid == CHARACTERISTIC_UUID && value != null) {
                activity.runOnUiThread {
                    messageEventSink?.success(value.toList())
                }
            }

            if (responseNeeded) {
                try {
                    gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, 0, null)
                } catch (e: SecurityException) {
                    Log.e(TAG, "SecurityException sending response", e)
                }
            }
        }

        override fun onDescriptorWriteRequest(
            device: BluetoothDevice,
            requestId: Int,
            descriptor: BluetoothGattDescriptor,
            preparedWrite: Boolean,
            responseNeeded: Boolean,
            offset: Int,
            value: ByteArray?
        ) {
            if (responseNeeded) {
                try {
                    gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, 0, null)
                } catch (e: SecurityException) {
                    Log.e(TAG, "SecurityException sending descriptor response", e)
                }
            }
        }
    }

    private fun startGattServer() {
        if (!hasBlePermissions()) {
            Log.w(TAG, "Missing BLE permissions for GATT server")
            return
        }
        try {
            gattServer = bluetoothManager.openGattServer(activity, gattServerCallback)

            val characteristic = BluetoothGattCharacteristic(
                CHARACTERISTIC_UUID,
                BluetoothGattCharacteristic.PROPERTY_WRITE or
                    BluetoothGattCharacteristic.PROPERTY_READ or
                    BluetoothGattCharacteristic.PROPERTY_NOTIFY,
                BluetoothGattCharacteristic.PERMISSION_WRITE or
                    BluetoothGattCharacteristic.PERMISSION_READ
            )

            val cccd = BluetoothGattDescriptor(
                CCCD_UUID,
                BluetoothGattDescriptor.PERMISSION_WRITE or BluetoothGattDescriptor.PERMISSION_READ
            )
            characteristic.addDescriptor(cccd)

            val service = BluetoothGattService(
                SERVICE_UUID,
                BluetoothGattService.SERVICE_TYPE_PRIMARY
            )
            service.addCharacteristic(characteristic)

            gattServer?.addService(service)
            Log.d(TAG, "GATT Server started with service $SERVICE_UUID")
        } catch (e: SecurityException) {
            Log.e(TAG, "SecurityException starting GATT server", e)
        }
    }

    private fun stopGattServer() {
        try {
            gattServer?.close()
            gattServer = null
            connectedCentrals.clear()
            Log.d(TAG, "GATT Server stopped")
        } catch (e: SecurityException) {
            Log.e(TAG, "SecurityException stopping GATT server", e)
        }
    }

    // ─── GATT Client (connects to peer and sends messages) ────────

    private val gattClientCallback = object : BluetoothGattCallback() {

        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            val device = gatt.device
            val name = try { device.name } catch (e: SecurityException) { null }

            if (newState == BluetoothProfile.STATE_CONNECTED) {
                Log.d(TAG, "GATT Client: connected to ${name ?: device.address}")
                try {
                    gatt.requestMtu(247)
                } catch (e: SecurityException) {
                    Log.e(TAG, "SecurityException requesting MTU", e)
                }
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                Log.d(TAG, "GATT Client: disconnected from ${name ?: device.address}")
                gattClient = null
                writeCharacteristic = null
                activity.runOnUiThread {
                    connectionEventSink?.success(mapOf(
                        "state" to "disconnected",
                        "address" to device.address,
                        "name" to (name ?: "Unknown")
                    ))
                }
            }
        }

        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            Log.d(TAG, "GATT Client: MTU changed to $mtu (status=$status)")
            try {
                gatt.discoverServices()
            } catch (e: SecurityException) {
                Log.e(TAG, "SecurityException discovering services", e)
            }
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS) {
                val service = gatt.getService(SERVICE_UUID)
                if (service != null) {
                    writeCharacteristic = service.getCharacteristic(CHARACTERISTIC_UUID)
                    Log.d(TAG, "GATT Client: found message characteristic")

                    val device = gatt.device
                    val name = try { device.name } catch (e: SecurityException) { null }
                    activity.runOnUiThread {
                        connectionEventSink?.success(mapOf(
                            "state" to "connected",
                            "address" to device.address,
                            "name" to (name ?: "Unknown")
                        ))
                    }

                    // Subscribe to notifications from the server
                    try {
                        gatt.setCharacteristicNotification(writeCharacteristic, true)
                        val cccd = writeCharacteristic?.getDescriptor(CCCD_UUID)
                        cccd?.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                        gatt.writeDescriptor(cccd)
                    } catch (e: SecurityException) {
                        Log.e(TAG, "SecurityException enabling notifications", e)
                    }
                } else {
                    Log.e(TAG, "GATT Client: messenger service not found on peer")
                }
            }
        }

        @Suppress("DEPRECATION")
        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic
        ) {
            val value = characteristic.value
            if (value != null) {
                Log.d(TAG, "GATT Client: received notification of ${value.size} bytes")
                activity.runOnUiThread {
                    messageEventSink?.success(value.toList())
                }
            }
        }
    }

    private fun connectToDevice(address: String, result: MethodChannel.Result) {
        if (!hasBlePermissions()) {
            result.error("PERMISSIONS", "Missing BLE permissions", null)
            return
        }
        try {
            val device = bluetoothAdapter?.getRemoteDevice(address)
            if (device == null) {
                result.error("DEVICE_NOT_FOUND", "Could not find device $address", null)
                return
            }
            gattClient = device.connectGatt(activity, false, gattClientCallback, BluetoothDevice.TRANSPORT_LE)
            Log.d(TAG, "GATT Client: connecting to $address...")
            result.success(true)
        } catch (e: SecurityException) {
            Log.e(TAG, "SecurityException connecting", e)
            result.error("SECURITY", e.message, null)
        } catch (e: IllegalArgumentException) {
            Log.e(TAG, "Invalid address: $address", e)
            result.error("INVALID_ADDRESS", e.message, null)
        }
    }

    private fun disconnectClient() {
        try {
            gattClient?.disconnect()
            gattClient?.close()
            gattClient = null
            writeCharacteristic = null
            Log.d(TAG, "GATT Client: disconnected")
        } catch (e: SecurityException) {
            Log.e(TAG, "SecurityException disconnecting", e)
        }
    }

    // ─── Send Message ──────────────────────────────────────────────

    @Suppress("DEPRECATION")
    private fun sendPacket(data: ByteArray): Boolean {
        // Try sending via GATT Client write (Phone A → Phone B's server)
        val characteristic = writeCharacteristic
        val client = gattClient
        if (characteristic != null && client != null) {
            return try {
                characteristic.value = data
                characteristic.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                val sent = client.writeCharacteristic(characteristic)
                Log.d(TAG, "GATT Client: write ${data.size} bytes, success=$sent")
                sent
            } catch (e: SecurityException) {
                Log.e(TAG, "SecurityException writing characteristic", e)
                false
            }
        }

        // Fallback: if someone is connected to our GATT server, send via notification
        val serverChar = gattServer?.getService(SERVICE_UUID)?.getCharacteristic(CHARACTERISTIC_UUID)
        if (serverChar != null && connectedCentrals.isNotEmpty()) {
            return try {
                serverChar.value = data
                var allSent = true
                for (device in connectedCentrals) {
                    val sent = gattServer?.notifyCharacteristicChanged(device, serverChar, false) ?: false
                    Log.d(TAG, "GATT Server: notify ${device.address} ${data.size} bytes, success=$sent")
                    if (!sent) allSent = false
                }
                allSent
            } catch (e: SecurityException) {
                Log.e(TAG, "SecurityException sending notification", e)
                false
            }
        }

        Log.w(TAG, "sendPacket: no connected peer")
        return false
    }

    // ─── Cleanup ───────────────────────────────────────────────────

    fun destroy() {
        stopScan()
        stopAdvertising()
        disconnectClient()
        stopGattServer()
        methodChannel.setMethodCallHandler(null)
    }
}
