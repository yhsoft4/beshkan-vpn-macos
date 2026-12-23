import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Remembers which admin broadcast message the user already dismissed, so
/// each message is shown only once per device (a changed message gets a new
/// id server-side and therefore shows again).
class NoticeStore {
  NoticeStore({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const String _key = 'beshkan_dismissed_message_id_v1';

  Future<int> readDismissedMessageId() async {
    final value = await _storage.read(key: _key);
    return int.tryParse(value ?? '') ?? 0;
  }

  Future<void> saveDismissedMessageId(int id) async {
    await _storage.write(key: _key, value: '$id');
  }
}
