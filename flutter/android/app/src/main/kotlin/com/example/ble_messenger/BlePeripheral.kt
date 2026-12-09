package com.example.ble_messenger

import android.Manifest
import android.app.Activity
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.*
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/** Single-peer foreground GATT server. All mutable state lives on the main thread. */
@Suppress("DEPRECATION", "MissingPermission")
class BlePeripheral(private val activity: Activity) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    companion object {
        const val PERMISSION_REQUEST = 8120
        val SERVICE: UUID = UUID.fromString("12345678-1234-1234-1234-1234567890ab")
        val CHARACTERISTIC: UUID = UUID.fromString("87654321-4321-4321-4321-ba0987654321")
        val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
    }
    private val main = Handler(Looper.getMainLooper())
    private val manager = activity.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
    private var sink: EventChannel.EventSink? = null
    private var server: BluetoothGattServer? = null
    private var characteristic: BluetoothGattCharacteristic? = null
    private var peer: BluetoothDevice? = null
    private var subscribed = false
    private var centralMode = false
    private var advertising = false
    private var advertiseCallback: AdvertiseCallback? = null
    private var prepareResult: MethodChannel.Result? = null
    private var startResult: MethodChannel.Result? = null
    private var sendResult: MethodChannel.Result? = null
    private val sendTimeout = Runnable { failSend("Bluetooth send timed out. Reconnect and retry.") }
    private val startTimeout = Runnable { finishStart("Bluetooth server startup timed out.") }
    private val peerTimeout = Runnable {
        if (!subscribed) {
            peer?.let { server?.cancelConnection(it) }
            clearPeer()
        }
    }
    private val adapterReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.getIntExtra(BluetoothAdapter.EXTRA_STATE, -1) == BluetoothAdapter.STATE_OFF) {
                closeServer()
                emit(mapOf("type" to "error", "message" to "Bluetooth is off. Turn it on and tap Retry."))
            }
        }
    }

    init {
        activity.registerReceiver(adapterReceiver, IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED))
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) { sink = events }
    override fun onCancel(arguments: Any?) { sink = null }
    private fun emit(event: Map<String, Any?>) { sink?.success(event) }
    private fun permissions(): Array<String> = if (Build.VERSION.SDK_INT >= 31) arrayOf(
        Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT,
        Manifest.permission.BLUETOOTH_ADVERTISE
    ) else arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "prepare" -> {
                    if (prepareResult != null) { result.error("busy", "Permission request already open", null); return }
                    val missing = permissions().filter { activity.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
                    if (missing.isNotEmpty()) {
                        prepareResult = result
                        activity.requestPermissions(missing.toTypedArray(), PERMISSION_REQUEST)
                    } else checkReady(result)
                }
                "start" -> start(result)
                "centralMode" -> {
                    centralMode = call.argument<Boolean>("enabled") == true
                    if (centralMode) {
                        stopAdvertising()
                        peer?.let { server?.cancelConnection(it) }
                        clearPeer()
                    } else if (server != null) startAdvertising()
                    result.success(null)
                }
                "sendFrame" -> sendFrame(call, result)
                "disconnect" -> {
                    peer?.let { server?.cancelConnection(it) }
                    clearPeer()
                    result.success(null)
                }
                "stop" -> { closeServer(); result.success(null) }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            val message = e.message ?: "Bluetooth operation failed"
            when {
                sendResult === result -> failSend(message)
                startResult === result -> finishStart(message)
                else -> result.error("bluetooth", message, null)
            }
        }
    }

    fun onPermissionsResult() {
        val result = prepareResult ?: return
        prepareResult = null
        if (permissions().any { activity.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }) {
            result.error("permission", "Allow Nearby devices (or Location on older Android) in app settings, then tap Retry.", null)
        } else checkReady(result)
    }

    private fun checkReady(result: MethodChannel.Result) {
        val adapter = manager.adapter
        when {
            adapter == null -> result.error("unsupported", "This device has no Bluetooth adapter.", null)
            !adapter.isEnabled -> result.error("disabled", "Turn on Bluetooth, then tap Retry.", null)
            !adapter.isMultipleAdvertisementSupported -> result.error("unsupported", "This phone does not support BLE advertising.", null)
            Build.VERSION.SDK_INT <= 30 && !(activity.getSystemService(Context.LOCATION_SERVICE) as LocationManager)
                .isProviderEnabled(LocationManager.GPS_PROVIDER) -> result.error("location", "Turn on Location for Bluetooth discovery on this Android version, then tap Retry.", null)
            else -> result.success(null)
        }
    }

    private fun start(result: MethodChannel.Result) {
        if (startResult != null) { result.error("busy", "Server is starting", null); return }
        if (server != null) { result.success(null); return }
        centralMode = false
        startResult = result
        main.postDelayed(startTimeout, 12000)
        try {
            server = manager.openGattServer(activity, callback)
            val value = BluetoothGattCharacteristic(CHARACTERISTIC,
                BluetoothGattCharacteristic.PROPERTY_WRITE or BluetoothGattCharacteristic.PROPERTY_INDICATE,
                BluetoothGattCharacteristic.PERMISSION_WRITE)
            value.addDescriptor(BluetoothGattDescriptor(CCCD,
                BluetoothGattDescriptor.PERMISSION_READ or BluetoothGattDescriptor.PERMISSION_WRITE))
            characteristic = value
            val service = BluetoothGattService(SERVICE, BluetoothGattService.SERVICE_TYPE_PRIMARY)
            service.addCharacteristic(value)
            if (server?.addService(service) != true) finishStart("Could not register Bluetooth service.")
        } catch (e: Exception) { finishStart(e.message ?: "Could not start Bluetooth server.") }
    }

    private fun finishStart(error: String? = null) {
        main.removeCallbacks(startTimeout)
        val result = startResult
        startResult = null
        if (error == null) result?.success(null) else {
            closeServer()
            result?.error("server", error, null)
        }
    }

    private fun startAdvertising() {
        if (centralMode || advertiseCallback != null) return
        val advertiser = manager.adapter.bluetoothLeAdvertiser
        if (advertiser == null) { finishStart("Bluetooth advertising is unavailable."); return }
        val callback = object : AdvertiseCallback() {
            override fun onStartSuccess(settings: AdvertiseSettings?) { main.post {
                if (advertiseCallback !== this) return@post
                advertising = true
                emit(mapOf("type" to "advertising", "active" to true))
                finishStart()
            } }
            override fun onStartFailure(errorCode: Int) { main.post {
                if (advertiseCallback !== this) return@post
                advertiseCallback = null
                advertising = false
                val message = "Bluetooth advertising failed ($errorCode). Toggle Bluetooth and retry."
                emit(mapOf("type" to "error", "message" to message))
                finishStart(message)
            } }
        }
        advertiseCallback = callback
        // UUID + flags fits legacy 31-byte advertisements. Peers can display the address.
        advertiser.startAdvertising(AdvertiseSettings.Builder().setConnectable(true)
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY).setTimeout(0).build(),
            AdvertiseData.Builder().addServiceUuid(ParcelUuid(SERVICE)).build(), callback)
    }

    private fun stopAdvertising() {
        advertiseCallback?.let { manager.adapter?.bluetoothLeAdvertiser?.stopAdvertising(it) }
        advertiseCallback = null
        advertising = false
        emit(mapOf("type" to "advertising", "active" to false))
    }

    private fun clearPeer() {
        main.removeCallbacks(peerTimeout)
        val previous = peer
        peer = null
        subscribed = false
        failSend("Peer disconnected.")
        if (previous != null) emit(mapOf("type" to "connection", "connected" to false, "deviceId" to previous.address))
    }

    private fun sendFrame(call: MethodCall, result: MethodChannel.Result) {
        val device = peer
        val value = characteristic
        val bytes = call.argument<ByteArray>("bytes")
        if (device == null || value == null || !subscribed || device.address != call.argument<String>("deviceId")) {
            result.error("disconnected", "No subscribed peer. Reconnect first.", null); return
        }
        if (bytes == null || bytes.size !in 7..20) { result.error("frame", "Invalid frame size", null); return }
        if (sendResult != null) { result.error("busy", "Another send is in progress", null); return }
        sendResult = result
        main.postDelayed(sendTimeout, 10000)
        val accepted = if (Build.VERSION.SDK_INT >= 33) {
            server?.notifyCharacteristicChanged(device, value, true, bytes) == BluetoothStatusCodes.SUCCESS
        } else {
            value.value = bytes
            server?.notifyCharacteristicChanged(device, value, true) == true
        }
        if (!accepted) failSend("Bluetooth rejected the message frame.")
    }

    private fun failSend(message: String) {
        main.removeCallbacks(sendTimeout)
        val result = sendResult
        sendResult = null
        result?.error("send", message, null)
    }

    private val callback = object : BluetoothGattServerCallback() {
        override fun onServiceAdded(status: Int, service: BluetoothGattService) { main.post {
            if (server == null || startResult == null) return@post
            if (status == BluetoothGatt.GATT_SUCCESS) startAdvertising() else finishStart("Service registration failed ($status).")
        } }
        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, newState: Int) { main.post {
            if (server == null) return@post
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                if (centralMode || (peer != null && peer?.address != device.address)) server?.cancelConnection(device)
                else {
                    peer = device
                    main.removeCallbacks(peerTimeout)
                    main.postDelayed(peerTimeout, 15000)
                }
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED && peer?.address == device.address) clearPeer()
        } }
        override fun onDescriptorReadRequest(device: BluetoothDevice, requestId: Int, offset: Int, descriptor: BluetoothGattDescriptor) { main.post {
            val valid = descriptor.uuid == CCCD && offset == 0 && device.address == peer?.address
            server?.sendResponse(device, requestId, if (valid) BluetoothGatt.GATT_SUCCESS else BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED,
                0, if (subscribed) BluetoothGattDescriptor.ENABLE_INDICATION_VALUE else BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE)
        } }
        override fun onDescriptorWriteRequest(device: BluetoothDevice, requestId: Int, descriptor: BluetoothGattDescriptor,
            preparedWrite: Boolean, responseNeeded: Boolean, offset: Int, value: ByteArray) { main.post {
            val enable = value.contentEquals(BluetoothGattDescriptor.ENABLE_INDICATION_VALUE)
            val disable = value.contentEquals(BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE)
            val valid = !centralMode && device.address == peer?.address && descriptor.uuid == CCCD &&
                !preparedWrite && offset == 0 && (enable || disable)
            if (responseNeeded) server?.sendResponse(device, requestId,
                if (valid) BluetoothGatt.GATT_SUCCESS else BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED, 0, null)
            if (valid) {
                subscribed = enable
                main.removeCallbacks(peerTimeout)
                if (!enable) main.postDelayed(peerTimeout, 15000)
                emit(mapOf("type" to "connection", "connected" to enable, "deviceId" to device.address,
                    "name" to (device.name ?: device.address)))
            }
        } }
        override fun onCharacteristicWriteRequest(device: BluetoothDevice, requestId: Int, characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean, responseNeeded: Boolean, offset: Int, value: ByteArray) { main.post {
            val valid = !centralMode && subscribed && device.address == peer?.address && characteristic.uuid == CHARACTERISTIC &&
                !preparedWrite && offset == 0 && value.size in 7..20
            if (responseNeeded) server?.sendResponse(device, requestId,
                if (valid) BluetoothGatt.GATT_SUCCESS else BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED, 0, null)
            if (valid) emit(mapOf("type" to "frame", "deviceId" to device.address, "bytes" to value))
        } }
        override fun onNotificationSent(device: BluetoothDevice, status: Int) { main.post {
            if (device.address != peer?.address) return@post
            if (status == BluetoothGatt.GATT_SUCCESS) {
                main.removeCallbacks(sendTimeout)
                val result = sendResult
                sendResult = null
                result?.success(null)
            } else failSend("Bluetooth indication failed ($status).")
        } }
    }

    private fun closeServer() {
        main.removeCallbacks(startTimeout)
        val pending = startResult
        startResult = null
        pending?.error("closed", "Bluetooth server stopped.", null)
        try { stopAdvertising() } catch (_: Exception) { advertiseCallback = null; advertising = false }
        try { peer?.let { server?.cancelConnection(it) } } catch (_: Exception) { }
        clearPeer()
        server?.close()
        server = null
        characteristic = null
        centralMode = false
    }

    fun dispose() {
        closeServer()
        prepareResult?.error("closed", "Activity closed.", null)
        prepareResult = null
        activity.unregisterReceiver(adapterReceiver)
        sink = null
    }
}
