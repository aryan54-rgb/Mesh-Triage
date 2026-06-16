import 'dart:async';
import 'package:flutter/material.dart';
import '../models/ble_device.dart';
import '../models/chat_message.dart';
import '../models/packet.dart';
import '../services/ble_channel.dart';

/// Screen 2: Chat window — send and receive messages over BLE GATT.
class ChatScreen extends StatefulWidget {
  final BleChannel ble;
  final BleDevice targetDevice;

  const ChatScreen({
    super.key,
    required this.ble,
    required this.targetDevice,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<ChatMessage> _messages = [];

  StreamSubscription? _messageSub;
  StreamSubscription? _connectionSub;

  bool _isConnected = false;
  bool _isConnecting = true;

  @override
  void initState() {
    super.initState();
    _listenToMessages();
    _listenToConnectionState();
    _connect();
  }

  Future<void> _connect() async {
    setState(() => _isConnecting = true);
    try {
      await widget.ble.connect(widget.targetDevice.address);
    } catch (e) {
      debugPrint('Connection failed: $e');
      if (mounted) {
        setState(() => _isConnecting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Connection failed: $e'),
            backgroundColor: const Color(0xFFFF6B6B),
          ),
        );
      }
    }
  }

  void _listenToConnectionState() {
    _connectionSub = widget.ble.connectionState.listen((event) {
      final state = event['state'] as String;
      if (mounted) {
        setState(() {
          _isConnected = state == 'connected';
          _isConnecting = false;
        });
      }
    });
  }

  void _listenToMessages() {
    _messageSub = widget.ble.incomingMessages.listen((data) {
      try {
        final packet = Packet.deserialize(data);
        if (mounted) {
          setState(() {
            _messages.add(ChatMessage(
              text: packet.payload,
              isMine: false,
              packetId: packet.packetId,
              timestamp: DateTime.fromMillisecondsSinceEpoch(packet.timestamp),
            ));
          });
          _scrollToBottom();
        }
      } catch (e) {
        debugPrint('Failed to parse incoming packet: $e');
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    if (text.length > Packet.maxPayloadChars) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Message too long (max 100 characters)'),
          backgroundColor: Color(0xFFFF6B6B),
        ),
      );
      return;
    }

    final packet = Packet(payload: text);
    final bytes = packet.serialize();

    _textController.clear();

    setState(() {
      _messages.add(ChatMessage(
        text: text,
        isMine: true,
        packetId: packet.packetId,
        timestamp: DateTime.fromMillisecondsSinceEpoch(packet.timestamp),
      ));
    });
    _scrollToBottom();

    final sent = await widget.ble.sendPacket(bytes);
    if (!sent && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to send message'),
          backgroundColor: Color(0xFFFF6B6B),
        ),
      );
    }
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _messageSub?.cancel();
    _connectionSub?.cancel();
    _textController.dispose();
    _scrollController.dispose();
    widget.ble.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          children: [
            Text(
              widget.targetDevice.name,
              style: const TextStyle(fontSize: 17),
            ),
            Text(
              _isConnecting
                  ? 'Connecting…'
                  : _isConnected
                      ? 'Connected'
                      : 'Disconnected',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: _isConnecting
                    ? const Color(0xFFFFBE0B)
                    : _isConnected
                        ? const Color(0xFF00D4AA)
                        : const Color(0xFFFF6B6B),
              ),
            ),
          ],
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Column(
        children: [
          // Connection status bar
          AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            height: _isConnected ? 0 : 40,
            width: double.infinity,
            clipBehavior: Clip.hardEdge,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: _isConnecting
                    ? [
                        const Color(0xFFFFBE0B).withValues(alpha: 0.15),
                        const Color(0xFFFFBE0B).withValues(alpha: 0.05),
                      ]
                    : [
                        const Color(0xFFFF6B6B).withValues(alpha: 0.15),
                        const Color(0xFFFF6B6B).withValues(alpha: 0.05),
                      ],
              ),
            ),
            child: Center(
              child: Text(
                _isConnecting
                    ? 'Establishing BLE connection…'
                    : 'Connection lost — go back and reconnect',
                style: TextStyle(
                  color: _isConnecting
                      ? const Color(0xFFFFBE0B)
                      : const Color(0xFFFF6B6B),
                  fontSize: 13,
                ),
              ),
            ),
          ),

          // Message list
          Expanded(
            child: _messages.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.chat_bubble_outline,
                          size: 56,
                          color: Colors.white.withValues(alpha: 0.1),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Send your first message',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.3),
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Messages are sent directly via BLE\nNo internet required',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.2),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      return _MessageBubble(message: _messages[index]);
                    },
                  ),
          ),

          // Input bar
          Container(
            padding: EdgeInsets.only(
              left: 16,
              right: 8,
              top: 12,
              bottom: MediaQuery.of(context).padding.bottom + 12,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A2E),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withValues(alpha: 0.06),
                ),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _textController,
                    maxLength: 100,
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                    decoration: InputDecoration(
                      hintText: 'Type a message…',
                      counterText: '',
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                      filled: true,
                      fillColor: const Color(0xFF16162B),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (_) => _sendMessage(),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: const Color(0xFF6C63FF),
                  borderRadius: BorderRadius.circular(24),
                  child: InkWell(
                    onTap: _sendMessage,
                    borderRadius: BorderRadius.circular(24),
                    child: const SizedBox(
                      width: 48,
                      height: 48,
                      child: Icon(
                        Icons.send_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  const _MessageBubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final isMine = message.isMine;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment:
            isMine ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (isMine) const Spacer(flex: 2),
          Flexible(
            flex: 5,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: isMine
                    ? const Color(0xFF6C63FF)
                    : const Color(0xFF1E1E38),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(isMine ? 18 : 4),
                  bottomRight: Radius.circular(isMine ? 4 : 18),
                ),
                boxShadow: [
                  BoxShadow(
                    color: (isMine
                            ? const Color(0xFF6C63FF)
                            : Colors.black)
                        .withValues(alpha: 0.2),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    message.text,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    message.formattedTime,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.5),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!isMine) const Spacer(flex: 2),
        ],
      ),
    );
  }
}
