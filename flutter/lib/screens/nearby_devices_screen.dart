import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../state/app_controller.dart';

class NearbyDevicesScreen extends StatelessWidget {
  const NearbyDevicesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final devices = controller.nearbyDevices;

    return RefreshIndicator(
      onRefresh: controller.startScanning,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _HeroBanner(controller: controller),
          const SizedBox(height: 16),
          Row(
            children: [
              Text('Nearby Devices',
                  style: Theme.of(context).textTheme.titleLarge),
              const Spacer(),
              TextButton.icon(
                onPressed: controller.busy ||
                        controller.connected ||
                        controller.diagnostics.scanning
                    ? null
                    : controller.startScanning,
                icon: const Icon(Icons.radar),
                label: const Text('Scan'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (devices.isEmpty)
            _EmptyState(controller: controller)
          else
            ...devices.map((device) => _DeviceCard(
                deviceName: device.name,
                deviceId: device.deviceId,
                rssi: device.rssi,
                lastSeen: device.lastSeen,
                connected: device.connected,
                onTap: controller.busy || controller.connected
                    ? null
                    : () => controller.connectToDevice(device))),
        ],
      ),
    );
  }
}

class _HeroBanner extends StatelessWidget {
  final AppController controller;

  const _HeroBanner({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [theme.colorScheme.primary, theme.colorScheme.secondary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Live BLE Discovery',
              style: theme.textTheme.titleLarge
                  ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
              'Advertising: ${controller.diagnostics.advertising ? 'On' : 'Off'} / Scanning: ${controller.diagnostics.scanning ? 'On' : 'Off'}',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: Colors.white.withValues(alpha: 0.9))),
          const SizedBox(height: 4),
          Text(
              'Open this app on both phones. Tap the other phone on just one device, then open Chat on both.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: Colors.white.withValues(alpha: 0.9))),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final AppController controller;

  const _EmptyState({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('No devices discovered yet.',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
                'Keep scanning while another Android phone runs BLE Messenger. Tap a device as soon as it appears.',
                style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 16),
            FilledButton.icon(
                onPressed: controller.busy ||
                        controller.connected ||
                        controller.diagnostics.scanning
                    ? null
                    : controller.startScanning,
                icon: const Icon(Icons.search),
                label: Text(controller.diagnostics.scanning
                    ? 'Scanning…'
                    : 'Scan now')),
          ],
        ),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final String deviceName;
  final String deviceId;
  final int rssi;
  final DateTime lastSeen;
  final bool connected;
  final VoidCallback? onTap;

  const _DeviceCard(
      {required this.deviceName,
      required this.deviceId,
      required this.rssi,
      required this.lastSeen,
      required this.connected,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final time = DateFormat.Hms().format(lastSeen);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: connected
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.primaryContainer,
          child: Icon(connected ? Icons.link : Icons.bluetooth,
              color: connected
                  ? Colors.white
                  : Theme.of(context).colorScheme.primary),
        ),
        title: Text(deviceName, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(deviceId, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text('RSSI: $rssi dBm / Last seen: $time'),
          ],
        ),
        trailing: connected
            ? const Chip(label: Text('Connected'))
            : const Icon(Icons.chevron_right),
      ),
    );
  }
}
