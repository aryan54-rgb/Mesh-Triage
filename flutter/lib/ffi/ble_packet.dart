import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'dart:convert';

/// Dart FFI binding for BLE packet serialization Go library
///
/// This module provides clean Dart wrappers around the CGO functions:
/// - BuildPacket(): Serializes a message into BLE packet bytes
/// - ParsePacket(): Deserializes packet bytes into a message
///
/// All communication happens via JSON strings for maximum portability.

// Load the shared library
DynamicLibrary _loadLibrary() {
  final override = Platform.environment['BLE_PACKET_LIBRARY'];
  if (override != null && override.isNotEmpty) {
    return DynamicLibrary.open(override);
  }
  if (Platform.isAndroid) {
    return DynamicLibrary.open('libble_packet.so');
  } else if (Platform.isIOS) {
    return DynamicLibrary.process();
  } else if (Platform.isMacOS) {
    return DynamicLibrary.open('libble_packet.dylib');
  } else if (Platform.isLinux) {
    return DynamicLibrary.open('libble_packet.so');
  } else if (Platform.isWindows) {
    return DynamicLibrary.open('libble_packet.dll');
  } else {
    throw UnsupportedError('Unsupported platform: ${Platform.operatingSystem}');
  }
}

final DynamicLibrary _lib = _loadLibrary();

// Native function signatures
typedef BuildPacketNative = Pointer<Utf8> Function(Pointer<Utf8> requestJSON);
typedef BuildPacketDart = Pointer<Utf8> Function(Pointer<Utf8> requestJSON);

typedef ParsePacketNative = Pointer<Utf8> Function(Pointer<Utf8> requestJSON);
typedef ParsePacketDart = Pointer<Utf8> Function(Pointer<Utf8> requestJSON);

typedef FreeStringNative = Void Function(Pointer<Utf8> ptr);
typedef FreeStringDart = void Function(Pointer<Utf8> ptr);

// Get function pointers
final BuildPacketDart _buildPacketNative =
    _lib.lookupFunction<BuildPacketNative, BuildPacketDart>('BuildPacket');

final ParsePacketDart _parsePacketNative =
    _lib.lookupFunction<ParsePacketNative, ParsePacketDart>('ParsePacket');

final FreeStringDart _freeStringNative =
    _lib.lookupFunction<FreeStringNative, FreeStringDart>('FreeString');

/// Response from BuildPacket operation
class BuildPacketResponse {
  final bool success;
  final List<int>? data;
  final String? error;

  BuildPacketResponse({
    required this.success,
    this.data,
    this.error,
  });

  factory BuildPacketResponse.fromJson(Map<String, dynamic> json) {
    List<int>? data;
    if (json['data'] != null) {
      // encoding/json marshals Go []byte as base64, not a JSON array.
      data = base64Decode(json['data'] as String);
    }

    return BuildPacketResponse(
      success: json['success'] as bool? ?? false,
      data: data,
      error: json['error'] as String?,
    );
  }

  @override
  String toString() =>
      'BuildPacketResponse(success: $success, dataLength: ${data?.length}, error: $error)';
}

/// Response from ParsePacket operation
class ParsePacketResponse {
  final bool success;
  final int? version;
  final int? messageId;
  final int? timestamp;
  final String? payload;
  final String? error;

  ParsePacketResponse({
    required this.success,
    this.version,
    this.messageId,
    this.timestamp,
    this.payload,
    this.error,
  });

  factory ParsePacketResponse.fromJson(Map<String, dynamic> json) {
    return ParsePacketResponse(
      success: json['success'] as bool? ?? false,
      version: json['version'] as int?,
      messageId: json['messageId'] as int?,
      timestamp: json['timestamp'] as int?,
      payload: json['payload'] as String?,
      error: json['error'] as String?,
    );
  }

  @override
  String toString() =>
      'ParsePacketResponse(success: $success, messageId: $messageId, payload: "$payload", error: $error)';
}

/// Build a BLE packet from messageID and payload
///
/// Returns a [BuildPacketResponse] with the serialized packet bytes if successful,
/// or error details if the operation fails.
///
/// Example:
/// ```dart
/// final response = buildPacket(42, 'Hello World');
/// if (response.success) {
///   final bytes = response.data!; // ready to send over BLE
///   print('Packet size: ${bytes.length} bytes');
/// } else {
///   print('Error: ${response.error}');
/// }
/// ```
BuildPacketResponse buildPacket(int messageId, String payload) {
  try {
    // Build request JSON
    final request = jsonEncode({
      'messageId': messageId,
      'payload': payload,
    });

    // Call native function
    final requestPtr = request.toNativeUtf8();
    try {
      final responsePtr = _buildPacketNative(requestPtr);
      try {
        final responseJson =
            jsonDecode(responsePtr.toDartString()) as Map<String, dynamic>;
        return BuildPacketResponse.fromJson(responseJson);
      } finally {
        _freeStringNative(responsePtr);
      }
    } finally {
      calloc.free(requestPtr);
    }
  } catch (e) {
    return BuildPacketResponse(
      success: false,
      error: 'FFI call failed: $e',
    );
  }
}

/// Parse a BLE packet from bytes
///
/// Returns a [ParsePacketResponse] with the deserialized message if successful,
/// or error details if the operation fails.
///
/// Example:
/// ```dart
/// final response = parsePacket([1, 0, 0, 0, 42, ...]);
/// if (response.success) {
///   print('Message: ${response.payload}');
///   print('From: ${response.messageId}');
/// } else {
///   print('Error: ${response.error}');
/// }
/// ```
ParsePacketResponse parsePacket(List<int> data) {
  try {
    // Build request JSON
    final request = jsonEncode({
      'data': base64Encode(data),
    });

    // Call native function
    final requestPtr = request.toNativeUtf8();
    try {
      final responsePtr = _parsePacketNative(requestPtr);
      try {
        final responseJson =
            jsonDecode(responsePtr.toDartString()) as Map<String, dynamic>;
        return ParsePacketResponse.fromJson(responseJson);
      } finally {
        _freeStringNative(responsePtr);
      }
    } finally {
      calloc.free(requestPtr);
    }
  } catch (e) {
    return ParsePacketResponse(
      success: false,
      error: 'FFI call failed: $e',
    );
  }
}
