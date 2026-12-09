import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_controller.dart';
import 'chat_screen.dart';
import 'diagnostics_screen.dart';
import 'nearby_devices_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  bool _bootstrapped = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_bootstrapped) {
      _bootstrapped = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<AppController>().initialize();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('BLE Messenger'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Chip(
              label: Text(controller.diagnostics.connectionStatus),
              side: BorderSide(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.2)),
            ),
          ),
        ],
      ),
      body: SafeArea(
          child: Column(children: [
        if (controller.busy) const LinearProgressIndicator(),
        if (controller.lastError != null)
          MaterialBanner(content: Text(controller.lastError!), actions: [
            TextButton(
                onPressed: controller.busy ? null : controller.startScanning,
                child: const Text('Retry')),
            TextButton(
                onPressed: controller.clearError, child: const Text('Dismiss')),
          ]),
        if (controller.connected)
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Expanded(
                    child: Text('Peer: ${controller.selectedDeviceId}',
                        overflow: TextOverflow.ellipsis)),
                TextButton(
                    onPressed: controller.busy || controller.sending
                        ? null
                        : controller.disconnect,
                    child: const Text('Disconnect')),
              ])),
        Expanded(
            child: IndexedStack(
          index: _index,
          children: const [
            NearbyDevicesScreen(),
            ChatScreen(),
            DiagnosticsScreen(),
          ],
        )),
      ])),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.radar_outlined),
              selectedIcon: Icon(Icons.radar),
              label: 'Nearby'),
          NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline),
              selectedIcon: Icon(Icons.chat_bubble),
              label: 'Chat'),
          NavigationDestination(
              icon: Icon(Icons.monitor_heart_outlined),
              selectedIcon: Icon(Icons.monitor_heart),
              label: 'Diagnostics'),
        ],
      ),
    );
  }
}
