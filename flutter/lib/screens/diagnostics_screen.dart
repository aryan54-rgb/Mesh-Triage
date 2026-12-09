import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_controller.dart';

class DiagnosticsScreen extends StatelessWidget {
  const DiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<AppController>();
    final stats = controller.diagnostics;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Diagnostics', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        _MetricGrid(
          stats: [
            _MetricCard(
                title: 'Packets Sent',
                value: stats.packetsSent.toString(),
                icon: Icons.upload_outlined),
            _MetricCard(
                title: 'Packets Received',
                value: stats.packetsReceived.toString(),
                icon: Icons.download_outlined),
            _MetricCard(
                title: 'Bytes Sent',
                value: stats.bytesSent.toString(),
                icon: Icons.data_usage_outlined),
            _MetricCard(
                title: 'Bytes Received',
                value: stats.bytesReceived.toString(),
                icon: Icons.storage_outlined),
            _MetricCard(
                title: 'Connection',
                value: stats.connectionStatus,
                icon: Icons.wifi_tethering_outlined),
            _MetricCard(
                title: 'RSSI',
                value: controller.rssiLabel,
                icon: Icons.ssid_chart_outlined),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Live Flags',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                _ToggleRow(label: 'Advertising', value: stats.advertising),
                const Divider(),
                _ToggleRow(label: 'Scanning', value: stats.scanning),
                const Divider(),
                _ToggleRow(
                    label: 'Active Link',
                    value: stats.connectionStatus == 'Connected'),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MetricGrid extends StatelessWidget {
  final List<_MetricCard> stats;

  const _MetricGrid({required this.stats});

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      childAspectRatio: 1.4,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      children: stats,
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _MetricCard(
      {required this.title, required this.value, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 10),
            Text(value,
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
            Text(title, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  final String label;
  final bool value;

  const _ToggleRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodyLarge)),
        Chip(
          label: Text(value ? 'On' : 'Off'),
          backgroundColor: value ? Colors.green.shade100 : Colors.grey.shade200,
        ),
      ],
    );
  }
}
