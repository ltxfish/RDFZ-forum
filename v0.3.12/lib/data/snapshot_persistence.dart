part of 'models.dart';

/// Fully detached, JSON-only snapshot. Direct map capture preserves the exact
/// synchronous save boundary; encoding can happen later/on a worker isolate.
class _QueuedSnapshot {
  _QueuedSnapshot(this.data);
  Map<String, dynamic> data;
  late Future<bool> task;
}

String _encodeForumSnapshot(Map<String, dynamic> data) => jsonEncode(data);
Map<String, dynamic> _decodeForumSnapshot(String raw) =>
    (jsonDecode(raw) as Map).cast<String, dynamic>();
