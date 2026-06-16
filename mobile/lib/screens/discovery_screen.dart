import 'dart:async';
import 'package:flutter/material.dart';
import '../models/ble_device.dart';
import '../services/ble_channel.dart';
import 'chat_screen.dart';

/// Screen 1: Discover nearby BLE devices advertising the messenger service.
class DiscoveryScreen extends StatefulWidget {
  const DiscoveryScreen({super.key});

  @override
  State<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends State<DiscoveryScreen>
    with SingleTickerProviderStateMixin {
  final BleChannel _ble = BleChannel();
  final Map<String, BleDevice> _devices = {};
  StreamSubscription? _scanSub;
  bool _isScanning = false;
  bool _serverStarted = false;

  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
    _initialize();
  }

  Future<void> _initialize() async {
    await _ble.requestPermissions();
    // Give Android time to process permission dialog
    await Future.delayed(const Duration(seconds: 2));
    await _startServer();
    _startScan();
  }

  Future<void> _startServer() async {
    try {
      await _ble.startServer();
      if (mounted) setState(() => _serverStarted = true);
    } catch (e) {
      debugPrint('Failed to start server: $e');
    }
  }

  void _startScan() {
    _scanSub?.cancel();
    _scanSub = _ble.scanResults.listen((device) {
      if (mounted) {
        setState(() {
          _devices[device.address] = device;
        });
      }
    });
    _ble.startScan();
    if (mounted) setState(() => _isScanning = true);
  }

  void _stopScan() {
    _ble.stopScan();
    _scanSub?.cancel();
    if (mounted) setState(() => _isScanning = false);
  }

  void _connectToDevice(BleDevice device) async {
    _stopScan();
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          ble: _ble,
          targetDevice: device,
        ),
      ),
    ).then((_) {
      if (mounted) _startScan();
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _scanSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final deviceList = _devices.values.toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));

    return Scaffold(
      appBar: AppBar(
        title: const Text('BLE Messenger'),
        actions: [
          // Server status indicator
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _serverStarted
                      ? const Color(0xFF00D4AA)
                      : Colors.grey,
                  boxShadow: _serverStarted
                      ? [
                          BoxShadow(
                            color: const Color(0xFF00D4AA).withValues(alpha: 0.5),
                            blurRadius: 8,
                            spreadRadius: 2,
                          ),
                        ]
                      : [],
                ),
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              _isScanning ? Icons.stop_circle_outlined : Icons.search,
              color: _isScanning
                  ? const Color(0xFFFF6B6B)
                  : const Color(0xFF6C63FF),
            ),
            onPressed: _isScanning ? _stopScan : _startScan,
            tooltip: _isScanning ? 'Stop Scanning' : 'Start Scanning',
          ),
        ],
      ),
      body: Column(
        children: [
          // Scanning indicator
          if (_isScanning)
            AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                return Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color.fromRGBO(108, 99, 255, 0.1 + 0.1 * _pulseController.value),
                        Color.fromRGBO(0, 212, 170, 0.05 + 0.05 * _pulseController.value),
                      ],
                    ),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(
                            Color.fromRGBO(108, 99, 255, 0.5 + 0.5 * _pulseController.value),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Scanning for nearby devices…',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 13,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

          // Device list
          Expanded(
            child: deviceList.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.bluetooth_searching,
                          size: 64,
                          color: Colors.white.withValues(alpha: 0.15),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _isScanning
                              ? 'Looking for devices…'
                              : 'Tap search to start scanning',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.4),
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: deviceList.length,
                    itemBuilder: (context, index) {
                      final device = deviceList[index];
                      return _DeviceTile(
                        device: device,
                        onTap: () => _connectToDevice(device),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  final BleDevice device;
  final VoidCallback onTap;

  const _DeviceTile({required this.device, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: const Color(0xFF1A1A2E),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          splashColor: const Color(0xFF6C63FF).withValues(alpha: 0.15),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: _signalColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.bluetooth,
                    color: _signalColor,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        device.address,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.4),
                          fontSize: 12,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _SignalBars(bars: device.signalBars),
                    const SizedBox(height: 4),
                    Text(
                      '${device.rssi} dBm',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.4),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right,
                  color: Colors.white.withValues(alpha: 0.3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color get _signalColor {
    if (device.rssi >= -50) return const Color(0xFF00D4AA);
    if (device.rssi >= -70) return const Color(0xFF6C63FF);
    if (device.rssi >= -85) return const Color(0xFFFFBE0B);
    return const Color(0xFFFF6B6B);
  }
}

class _SignalBars extends StatelessWidget {
  final int bars;
  const _SignalBars({required this.bars});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(4, (i) {
        final height = 6.0 + i * 4.0;
        final active = i < bars;
        return Container(
          width: 4,
          height: height,
          margin: const EdgeInsets.only(left: 2),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF00D4AA)
                : Colors.white.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(2),
          ),
        );
      }),
    );
  }
}
