import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpClient, InternetAddress, InternetAddressType;

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;

/// The public address the internet sees while the VPN is up.
class ExitIp {
  const ExitIp({required this.ip, this.country = '', this.countryCode = '', this.city = '', this.isp = '', this.approximate = false});

  /// True when this is only the address the app dials (the server's entrance), not a measured exit: a server behind
  /// an Iran tunnel or a CDN exits somewhere else entirely.
  final bool approximate;
  final String ip;
  final String country;
  final String countryCode;
  final String city;
  final String isp;

  /// "آلمان • Frankfurt • Hetzner" -- whichever parts are known.
  String get summary {
    final parts = <String>[
      faCountryName(countryCode, country),
      city,
      isp,
    ].where((part) => part.isNotEmpty).toList();
    return parts.isEmpty ? 'مشخصات کشور در دسترس نیست' : parts.join(' • ');
  }
}

const Map<String, String> _faCountries = {
  'DE': 'آلمان',
  'NL': 'هلند',
  'US': 'آمریکا',
  'GB': 'انگلیس',
  'FR': 'فرانسه',
  'TR': 'ترکیه',
  'AE': 'امارات',
  'CA': 'کانادا',
  'FI': 'فنلاند',
  'SE': 'سوئد',
  'CH': 'سوئیس',
  'AT': 'اتریش',
  'IT': 'ایتالیا',
  'ES': 'اسپانیا',
  'PL': 'لهستان',
  'RU': 'روسیه',
  'JP': 'ژاپن',
  'SG': 'سنگاپور',
  'IR': 'ایران',
  'AM': 'ارمنستان',
  'GE': 'گرجستان',
  'IN': 'هند',
};

String faCountryName(String code, String fallback) => _faCountries[code.toUpperCase()] ?? (fallback.isNotEmpty ? fallback : code);

/// Describes the address the internet sees while the VPN is up.
///
/// The app's own traffic is outside the tunnel (the VPN plugin excludes it), so
/// asking an IP-lookup service "what is my IP?" from the phone returns the
/// phone's real address, not the VPN's. A VLESS server exits straight onto the
/// internet from its own address, so that address is looked up instead.
class IpService {
  static const _fields = 'success,ip,country,country_code,city,connection';

  static ExitIp? _fromWho(dynamic body, {String? ip, bool approximate = false}) {
    if (body is! Map || body['success'] == false) return null;
    final found = ip ?? '${body['ip'] ?? ''}';
    if (found.isEmpty) return null;
    final connection = body['connection'];
    return ExitIp(
      ip: found,
      country: '${body['country'] ?? ''}',
      countryCode: '${body['country_code'] ?? ''}'.toUpperCase(),
      city: '${body['city'] ?? ''}',
      isp: connection is Map ? '${connection['isp'] ?? connection['org'] ?? ''}' : '',
      approximate: approximate,
    );
  }

  /// The address the internet really sees: asks an IP-lookup service THROUGH the tunnel, via the core's local HTTP
  /// proxy ([proxyPort], 127.0.0.1). This is the only answer that is right for a server that forwards traffic
  /// elsewhere (an Iran tunnel entrance that exits in the Netherlands, a CDN route that exits at the origin).
  /// Returns null when the proxy does not answer; the caller may then fall back to [lookupAddress].
  Future<ExitIp?> lookupExit({required int proxyPort}) async {
    final inner = HttpClient()
      ..findProxy = ((_) => 'PROXY 127.0.0.1:$proxyPort')
      ..connectionTimeout = const Duration(seconds: 8);
    final client = IOClient(inner);
    try {
      // Right after "connected" the tunnel can take a moment to carry traffic.
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          final response = await client.get(Uri.https('ipwho.is', '/', {'fields': _fields})).timeout(const Duration(seconds: 8));
          if (response.statusCode == 200) {
            final info = _fromWho(jsonDecode(response.body));
            if (info != null) return info;
          }
        } catch (_) {}
        try {
          final response = await client.get(Uri.https('api.ipify.org', '/', {'format': 'json'})).timeout(const Duration(seconds: 8));
          if (response.statusCode == 200) {
            final body = jsonDecode(response.body);
            if (body is Map && '${body['ip'] ?? ''}'.isNotEmpty) return ExitIp(ip: '${body['ip']}');
          }
        } catch (_) {}
        if (attempt < 2) await Future<void>.delayed(const Duration(seconds: 2));
      }
      return null;
    } finally {
      client.close();
    }
  }

  /// [address] is the server host from its link: an IP, or a domain that is resolved first.
  /// Returns null only when [address] cannot be turned into an IP at all. The result is only the server's
  /// ENTRANCE (marked [ExitIp.approximate]); [lookupExit] is the real exit.
  Future<ExitIp?> lookupAddress(String address, {http.Client? client}) async {
    final ip = await _resolve(address);
    if (ip == null) return null;
    final c = client ?? http.Client();
    try {
      try {
        final response = await c.get(Uri.https('ipwho.is', '/$ip', {'fields': _fields})).timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final info = _fromWho(jsonDecode(response.body), ip: ip, approximate: true);
          if (info != null) return info;
        }
      } catch (_) {}
      // The lookup service did not answer: the IP itself is still worth showing.
      return ExitIp(ip: ip, approximate: true);
    } finally {
      if (client == null) c.close();
    }
  }

  Future<String?> _resolve(String address) async {
    final host = address.trim();
    if (host.isEmpty) return null;
    if (InternetAddress.tryParse(host) != null) return host;
    try {
      final found = await InternetAddress.lookup(host).timeout(const Duration(seconds: 6));
      for (final entry in found) {
        if (entry.type == InternetAddressType.IPv4) return entry.address;
      }
      return found.isEmpty ? null : found.first.address;
    } catch (_) {
      return null;
    }
  }
}
