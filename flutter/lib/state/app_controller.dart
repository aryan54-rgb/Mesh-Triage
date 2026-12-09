import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/ble_device.dart';
import '../models/chat_message.dart';
import '../models/diagnostics_stats.dart';
import '../services/ble_transport_service.dart';
import '../services/packet_codec_service.dart';

class AppController extends ChangeNotifier {
  final BleTransportService _transport;
  final PacketCodecService _codec;
  final List<BleDeviceInfo> _devices = [];
  final List<ChatMessage> _messages = [];
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Set<String> _receivedIds = {};
  DiagnosticsStats _diagnostics = DiagnosticsStats.initial();
  String? _selectedDeviceId, _lastError;
  bool _initialized = false,
      _busy = false,
      _sending = false,
      _connected = false,
      _disposed = false;
  int _messageId = Random().nextInt(0x7fffffff);

  AppController(
      {BleTransportService? bleTransportService,
      PacketCodecService? packetCodecService})
      : _transport = bleTransportService ?? BleTransportService(),
        _codec = packetCodecService ?? PacketCodecService() {
    _subscriptions.add(_transport.discoveredDevices.listen((device) {
      final index =
          _devices.indexWhere((item) => item.deviceId == device.deviceId);
      final value = BleDeviceInfo(
          deviceId: device.deviceId,
          name: device.name,
          rssi: device.rssi,
          lastSeen: device.lastSeen,
          connected: device.deviceId == _selectedDeviceId);
      if (index >= 0) {
        _devices[index] = value;
      } else {
        _devices.add(value);
      }
      _devices.sort((a, b) => b.rssi.compareTo(a.rssi));
      _notify();
    }));
    _subscriptions.add(_transport.incomingBytes.listen(_receive));
    _subscriptions.add(_transport.errors.listen(_setError));
    _subscriptions.add(_transport.connectionSnapshots.listen((snapshot) {
      final wasConnected = _connected;
      final previousPeer = _selectedDeviceId;
      _connected = snapshot.connected;
      _selectedDeviceId = snapshot.connected ? snapshot.deviceId : null;
      for (var i = 0; i < _devices.length; i++) {
        _devices[i] = _devices[i]
            .copyWith(connected: _devices[i].deviceId == _selectedDeviceId);
      }
      _diagnostics = _diagnostics.copyWith(
          connectionStatus: snapshot.status,
          rssi: snapshot.rssi,
          clearRssi: snapshot.rssi == null,
          advertising: _transport.isAdvertising,
          scanning: _transport.isScanning);
      if (_connected && (!wasConnected || previousPeer != _selectedDeviceId)) {
        _receivedIds.clear();
        _system(
            'Connected to $_selectedDeviceId. Both phones can now send messages.');
      } else if (wasConnected && !_connected) {
        _system('Disconnected. Scan to connect again.');
      }
      _notify();
    }));
  }

  List<BleDeviceInfo> get nearbyDevices => List.unmodifiable(_devices);
  List<ChatMessage> get messages => List.unmodifiable(_messages);
  DiagnosticsStats get diagnostics => _diagnostics;
  String? get selectedDeviceId => _selectedDeviceId;
  String? get lastError => _lastError;
  bool get initialized => _initialized;
  bool get busy => _busy;
  bool get sending => _sending;
  bool get connected => _connected;
  bool get canSend => _connected && !_busy && !_sending;
  String get rssiLabel =>
      _diagnostics.rssi == null ? '--' : '${_diagnostics.rssi} dBm';
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void clearError() {
    _lastError = null;
    _notify();
  }

  void _setError(Object error) {
    _lastError = error is PlatformException
        ? error.message ?? error.code
        : error.toString();
    _notify();
  }

  void _append(ChatMessage message) {
    _messages.add(message);
    if (_messages.length > 500) _messages.removeAt(0);
  }

  void _system(String text) => _append(ChatMessage(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      direction: ChatMessageDirection.system,
      text: text,
      timestamp: DateTime.now()));
  Future<void> _action(Future<void> Function() run) async {
    if (_busy || _disposed) return;
    _busy = true;
    _lastError = null;
    _notify();
    try {
      await run();
    } catch (error) {
      _setError(error);
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> initialize() => _action(() async {
        final probe = _codec.buildPacket(messageId: 0, payload: 'ready');
        if (!probe.success || probe.data == null) {
          throw StateError('Packet library unavailable: ${probe.error}');
        }
        final parsed = _codec.parsePacket(probe.data!);
        if (!parsed.success || parsed.payload != 'ready') {
          throw StateError('Packet library self-check failed.');
        }
        await _transport.initialize();
        await _transport.startAdvertising(localName: 'BLE Messenger');
        _initialized = true;
        await _transport.startScanning();
        _syncFlags();
      });
  void _syncFlags() {
    _diagnostics = _diagnostics.copyWith(
        advertising: _transport.isAdvertising, scanning: _transport.isScanning);
  }

  Future<void> startScanning() async {
    if (!_initialized) return initialize();
    await _action(() async {
      if (_connected) return;
      _devices.clear();
      await _transport.startAdvertising(localName: 'BLE Messenger');
      await _transport.startScanning();
      _syncFlags();
    });
  }

  Future<void> connectToDevice(BleDeviceInfo device) =>
      _action(() => _transport.connect(device.deviceId));
  Future<void> disconnect() => _action(_transport.disconnect);
  Future<bool> sendMessage(String text) async {
    if (_sending || _disposed) return false;
    final payload = text.trim();
    if (payload.isEmpty) return false;
    if (!canSend) {
      _setError('Connect to a nearby phone first.');
      return false;
    }
    if (utf8.encode(payload).length > 512) {
      _setError('Message is too long. Maximum: 512 UTF-8 bytes.');
      return false;
    }
    _sending = true;
    _lastError = null;
    _notify();
    try {
      final id = _messageId++ & 0xffffffff;
      final response = _codec.buildPacket(messageId: id, payload: payload);
      if (!response.success || response.data == null) {
        throw StateError('Packet encoding failed: ${response.error}');
      }
      await _transport.sendBytes(response.data!);
      _diagnostics = _diagnostics.copyWith(
          packetsSent: _diagnostics.packetsSent + 1,
          bytesSent: _diagnostics.bytesSent + response.data!.length);
      _append(ChatMessage(
          id: 'sent-$id',
          direction: ChatMessageDirection.sent,
          text: payload,
          timestamp: DateTime.now(),
          messageId: id,
          rawBytes: response.data));
      return true;
    } catch (error) {
      _setError(error);
      return false;
    } finally {
      _sending = false;
      _notify();
    }
  }

  void _receive(List<int> bytes) {
    final response = _codec.parsePacket(bytes);
    if (!response.success) {
      _setError('Received an invalid message: ${response.error}');
      return;
    }
    final key =
        '$_selectedDeviceId:${response.messageId}:${response.timestamp}';
    if (!_receivedIds.add(key)) return;
    if (_receivedIds.length > 500) _receivedIds.remove(_receivedIds.first);
    final seconds = response.timestamp;
    final timestamp = seconds != null && seconds >= 0 && seconds <= 253402300799
        ? DateTime.fromMillisecondsSinceEpoch(seconds * 1000)
        : DateTime.now();
    _diagnostics = _diagnostics.copyWith(
        packetsReceived: _diagnostics.packetsReceived + 1,
        bytesReceived: _diagnostics.bytesReceived + bytes.length);
    _append(ChatMessage(
        id: 'received-$key',
        direction: ChatMessageDirection.received,
        text: response.payload ?? '',
        timestamp: timestamp,
        senderId: _selectedDeviceId,
        messageId: response.messageId,
        rawBytes: bytes));
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_transport.dispose().catchError((Object _) {}));
    super.dispose();
  }
}
