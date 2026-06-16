/// A single chat message for display in the chat screen.
class ChatMessage {
  final String text;
  final bool isMine;
  final DateTime timestamp;
  final int packetId;

  ChatMessage({
    required this.text,
    required this.isMine,
    required this.packetId,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  String get formattedTime {
    final h = timestamp.hour.toString().padLeft(2, '0');
    final m = timestamp.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}
