import 'dart:async';
import 'package:flutter/services.dart';
import '../models/ble_device.dart';

/// Platform channel interface between Flutter and native Android BLE code.
class BleChannel {
  static const _methodChannel = MethodChannel('com.blemessenger/ble');
  static const _scanEventChannel = EventChannel('com.blemessenger/ble/scan');
  static const _messageEventChannel = EventChannel('com.blemessenger/ble/messages');
  static const _connectionEventChannel = EventChannel('com.blemessenger/ble/connection');

  Stream<BleDevice>? _scanStream;
  Stream<Uint8List>? _messageStream;
  Stream<Map<String, dynamic>>? _connectionStream;

  /// Stream of discovered BLE devices from the native scanner.
  Stream<BleDevice> get scanResults {
    _scanStream ??= _scanEventChannel
        .receiveBroadcastStream()
        .map((event) {
          final map = Map<String, dynamic>.from(event as Map);
          return BleDevice(
            name: map['name'] as String? ?? 'Unknown',
            address: map['address'] as String,
            rssi: map['rssi'] as int? ?? -100,
          );
        });
    return _scanStream!;
  }

  /// Stream of raw incoming packet bytes from a connected peer.
  Stream<Uint8List> get incomingMessages {
    _messageStream ??= _messageEventChannel
        .receiveBroadcastStream()
        .map((event) => Uint8List.fromList(List<int>.from(event as List)));
    return _messageStream!;
  }

  /// Stream of connection state changes.
  Stream<Map<String, dynamic>> get connectionState {
    _connectionStream ??= _connectionEventChannel
        .receiveBroadcastStream()
        .map((event) => Map<String, dynamic>.from(event as Map));
    return _connectionStream!;
  }

  Future<void> startServer() async {
    await _methodChannel.invokeMethod('startServer');
  }

  Future<void> stopServer() async {
    await _methodChannel.invokeMethod('stopServer');
  }

  Future<void> startScan() async {
    await _methodChannel.invokeMethod('startScan');
  }

  Future<void> stopScan() async {
    await _methodChannel.invokeMethod('stopScan');
  }

  Future<bool> connect(String address) async {
    final result = await _methodChannel.invokeMethod<bool>(
      'connect',
      {'address': address},
    );
    return result ?? false;
  }

  Future<void> disconnect() async {
    await _methodChannel.invokeMethod('disconnect');
  }

  Future<bool> sendPacket(Uint8List data) async {
    final result = await _methodChannel.invokeMethod<bool>(
      'sendPacket',
      {'data': data},
    );
    return result ?? false;
  }

  Future<bool> requestPermissions() async {
    final result = await _methodChannel.invokeMethod<bool>('requestPermissions');
    return result ?? false;
  }
}
