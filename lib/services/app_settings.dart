import 'dart:convert';
import 'dart:io' show InternetAddress;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// User-adjustable connection and app preferences, kept on this phone only.
///
/// Defaults keep the connection behaving as before: everything goes through the
/// VPN (apart from the apps chosen on the "apps outside the tunnel" screen).
class AppSettings {
  const AppSettings({
    this.routing = 'all',
    this.blockAds = false,
    this.bypassLan = false,
    this.ipv6 = true,
    this.dns = 'auto',
    this.customDns = '',
    this.autoConnect = false,
    this.showIp = true,
    this.debugLog = false,
  });

  /// 'all' = everything through the VPN, 'ir-direct' = Iranian sites/IPs bypass it.
  final String routing;
  final bool blockAds;
  final bool bypassLan;

  /// false = IPv6 destinations are blocked so apps fall back to IPv4.
  final bool ipv6;

  /// 'auto' | 'cloudflare' | 'google' | 'custom'
  final String dns;
  final String customDns;
  final bool autoConnect;
  final bool showIp;

  /// Verbose core logging for troubleshooting only: it floods the log and slows heavy traffic.
  final bool debugLog;

  static const AppSettings defaults = AppSettings();

  static const Map<String, List<String>> _dnsPresets = {
    'cloudflare': ['1.1.1.1', '1.0.0.1'],
    'google': ['8.8.8.8', '8.8.4.4'],
  };

  /// "1.1.1.1, 9.9.9.9" -> valid IP literals only (at most three).
  static List<String> parseDnsList(String text) {
    return text
        .split(RegExp(r'[\s,;]+'))
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty && InternetAddress.tryParse(part) != null)
        .take(3)
        .toList();
  }

  /// DNS servers to write into the core config; empty = leave the plugin default (8.8.8.8).
  List<String> dnsServers() {
    if (dns == 'custom') return parseDnsList(customDns);
    return _dnsPresets[dns] ?? const [];
  }

  /// Whether any of these settings changes the connection config (versus app-only options).
  bool sameConnectionAs(AppSettings other) =>
      routing == other.routing &&
      blockAds == other.blockAds &&
      bypassLan == other.bypassLan &&
      ipv6 == other.ipv6 &&
      dns == other.dns &&
      customDns == other.customDns &&
      debugLog == other.debugLog;

  AppSettings copyWith({
    String? routing,
    bool? blockAds,
    bool? bypassLan,
    bool? ipv6,
    String? dns,
    String? customDns,
    bool? autoConnect,
    bool? showIp,
    bool? debugLog,
  }) {
    return AppSettings(
      routing: routing ?? this.routing,
      blockAds: blockAds ?? this.blockAds,
      bypassLan: bypassLan ?? this.bypassLan,
      ipv6: ipv6 ?? this.ipv6,
      dns: dns ?? this.dns,
      customDns: customDns ?? this.customDns,
      autoConnect: autoConnect ?? this.autoConnect,
      showIp: showIp ?? this.showIp,
      debugLog: debugLog ?? this.debugLog,
    );
  }

  Map<String, dynamic> toJson() => {
        'routing': routing,
        'blockAds': blockAds,
        'bypassLan': bypassLan,
        'ipv6': ipv6,
        'dns': dns,
        'customDns': customDns,
        'autoConnect': autoConnect,
        'showIp': showIp,
        'debugLog': debugLog,
      };

  /// Tolerant parsing: unknown or badly typed values fall back to the defaults.
  factory AppSettings.fromJson(Map<String, dynamic> json) {
    bool flag(String key, bool fallback) => json[key] is bool ? json[key] as bool : fallback;
    final routing = json['routing'];
    final dns = json['dns'];
    final customDns = json['customDns'];
    return AppSettings(
      routing: routing == 'ir-direct' || routing == 'all' ? routing as String : defaults.routing,
      blockAds: flag('blockAds', defaults.blockAds),
      bypassLan: flag('bypassLan', defaults.bypassLan),
      ipv6: flag('ipv6', defaults.ipv6),
      dns: dns == 'auto' || dns == 'cloudflare' || dns == 'google' || dns == 'custom' ? dns as String : defaults.dns,
      customDns: customDns is String ? (customDns.length > 120 ? customDns.substring(0, 120) : customDns) : '',
      autoConnect: flag('autoConnect', defaults.autoConnect),
      showIp: flag('showIp', defaults.showIp),
      debugLog: flag('debugLog', defaults.debugLog),
    );
  }
}

class SettingsStore {
  SettingsStore({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const String _key = 'beshkan_app_settings_v2';

  Future<AppSettings> read() async {
    try {
      final value = await _storage.read(key: _key);
      if (value == null || value.isEmpty) return AppSettings.defaults;
      final decoded = jsonDecode(value);
      if (decoded is Map) return AppSettings.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {}
    return AppSettings.defaults;
  }

  Future<void> save(AppSettings settings) async {
    try {
      await _storage.write(key: _key, value: jsonEncode(settings.toJson()));
    } catch (_) {}
  }
}
