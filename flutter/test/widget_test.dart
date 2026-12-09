import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ble_messenger/state/app_controller.dart';
import 'package:ble_messenger/screens/home_shell.dart';
import 'fake_transport.dart';

void main() {
  testWidgets(
    'chat disables sending until connected and shows startup failures',
    (tester) async {
      final transport = FakeTransport()..startupError = 'Enable Bluetooth';
      final controller = AppController(bleTransportService: transport);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: controller,
          child: const MaterialApp(home: HomeShell()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Enable Bluetooth'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      final send = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Send'),
          matching: find.byWidgetPredicate((widget) => widget is FilledButton),
        ),
      );
      expect(send.onPressed, isNull);
      // A phone with the keyboard open must scroll rather than overflow.
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
}
