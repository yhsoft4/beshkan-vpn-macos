import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/client_session.dart';

/// The last server list the panel returned, kept on the phone so the app can open straight onto the dashboard
/// (instead of waiting for the network) and still show servers when the panel is slow or unreachable.
class ServerCacheStore {
  ServerCacheStore({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const String _key = 'beshkan_servers_cache_v1';

  Future<void> save(List<VpnServer> servers) async {
    try {
      await _storage.write(key: _key, value: jsonEncode(servers.map((server) => server.toJson()).toList()));
    } catch (_) {
      // Caching is best effort.
    }
  }

  Future<List<VpnServer>> read() async {
    try {
      final value = await _storage.read(key: _key);
      if (value == null || value.isEmpty) return const [];
      final rows = jsonDecode(value) as List;
      return rows.whereType<Map>().map((row) => VpnServer.fromCacheJson(Map<String, dynamic>.from(row))).where((server) => server.uri.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
  }
}
