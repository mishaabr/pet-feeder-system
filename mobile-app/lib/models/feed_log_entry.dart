// lib/models/feed_log_entry.dart
class FeedLogEntry {
  final int id;
  final String? scheduleId;
  final String source; // 'manual' / 'auto'
  final DateTime timestamp;
  final int grams;
  final String? note;

  FeedLogEntry({
    required this.id,
    required this.scheduleId,
    required this.source,
    required this.timestamp,
    required this.grams,
    required this.note,
  });
}
