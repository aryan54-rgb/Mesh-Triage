enum ChatMessageDirection {
  sent,
  received,
  system,
}

class ChatMessage {
  final String id;
  final ChatMessageDirection direction;
  final String text;
  final DateTime timestamp;
  final String? senderId;
  final int? messageId;
  final List<int>? rawBytes;

  const ChatMessage({
    required this.id,
    required this.direction,
    required this.text,
    required this.timestamp,
    this.senderId,
    this.messageId,
    this.rawBytes,
  });
}
