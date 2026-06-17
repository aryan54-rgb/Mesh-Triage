import 'package:flutter/material.dart';

import 'screens/home_shell.dart';
import 'state/app_controller.dart';
import 'theme/app_theme.dart';
import 'package:provider/provider.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BLEMessengerApp());
}

class BLEMessengerApp extends StatelessWidget {
  const BLEMessengerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AppController(),
      child: MaterialApp(
        title: 'BLE Messenger',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(),
        home: const HomeShell(),
      ),
    );
  }
}
