import 'package:flutter_test/flutter_test.dart';
import 'package:ble_messenger/state/app_controller.dart';
import 'package:ble_messenger/ffi/ble_packet.dart';
import 'package:ble_messenger/models/chat_message.dart';
import 'fake_transport.dart';

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeTransport transport;
  late AppController controller;
  setUp(() {
    transport = FakeTransport();
    controller = AppController(bleTransportService: transport);
  });
  tearDown(() async {
    controller.dispose();
    await flush();
  });
  test('handles startup errors and retry', () async {
    transport.startupError = 'Permission denied';
    await controller.initialize();
    expect(controller.initialized, isFalse);
    expect(controller.lastError, contains('Permission denied'));
    transport.startupError = null;
    await controller.initialize();
    expect(controller.initialized, isTrue);
    expect(controller.lastError, isNull);
  });
  test('both peer roles can send, receive, and clear state on disconnection',
      () async {
    await controller.initialize();
    expect(await controller.sendMessage('offline'), isFalse);
    await transport.connect('peer');
    await flush();
    expect(controller.canSend, isTrue);
    expect(await controller.sendMessage('Hi 🌍'), isTrue);
    expect(parsePacket(transport.sent.single).payload, 'Hi 🌍');
    final incoming = buildPacket(42, 'Reply').data!;
    transport.incoming.add(incoming);
    transport.incoming.add(incoming);
    await flush();
    expect(controller.diagnostics.packetsReceived, 1);
    expect(
        controller.messages
            .where((m) => m.direction == ChatMessageDirection.received)
            .length,
        1);
    await controller.disconnect();
    await flush();
    expect(controller.canSend, isFalse);
    expect(controller.selectedDeviceId, isNull);
    expect(controller.diagnostics.rssi, isNull);
  });
  test('failed sends are not counted and byte limit applies to Unicode',
      () async {
    await transport.connect('peer');
    await flush();
    expect(await controller.sendMessage('🌍' * 129), isFalse);
    expect(transport.sent, isEmpty);
    transport.failSend = true;
    expect(await controller.sendMessage('retry me'), isFalse);
    expect(controller.lastError, contains('Link lost'));
    expect(controller.diagnostics.packetsSent, 0);
    expect(controller.sending, isFalse);
  });
}
