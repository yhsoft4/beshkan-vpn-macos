import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Per-device list of package names the user personally chose to exclude
/// from the VPN tunnel, in addition to whatever the admin has configured
/// server-side. Kept local (not synced to the account) since it is a
/// per-phone preference, not a per-account one.
class BypassAppsStore {
  BypassAppsStore({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const String _key = 'beshkan_user_bypass_apps_v1';

  Future<Set<String>> read() async {
    final value = await _storage.read(key: _key);
    if (value == null || value.isEmpty) return {};
    try {
      final decoded = jsonDecode(value);
      if (decoded is List) return decoded.map((e) => e.toString()).toSet();
    } catch (_) {}
    return {};
  }

  Future<void> save(Set<String> packages) async {
    await _storage.write(key: _key, value: jsonEncode(packages.toList()));
  }
}
