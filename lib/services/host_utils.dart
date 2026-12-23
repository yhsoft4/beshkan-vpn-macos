import 'dart:io' show InternetAddress, InternetAddressType;

const _privateDomains = ['lan', 'localdomain', 'example', 'invalid', 'localhost', 'test', 'local', 'home.arpa', 'internal'];

/// Same notion of "private" as Xray's own check: private IPs, special-use domains and dotless names.
bool isPrivateHost(String address) {
  final host = address.trim().toLowerCase().replaceAll(RegExp(r'\.$'), '');
  final ip = InternetAddress.tryParse(host);
  if (ip != null) {
    if (ip.type == InternetAddressType.IPv6) {
      return ip.isLoopback || host.startsWith('fc') || host.startsWith('fd') || host.startsWith('fe80');
    }
    final p = ip.rawAddress;
    final a = p[0];
    final b = p[1];
    return a == 0 || a == 10 || a == 127 || (a == 100 && b >= 64 && b <= 127) || (a == 169 && b == 254) || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168) || (a == 198 && (b == 18 || b == 19));
  }
  if (!host.contains('.')) return true;
  return _privateDomains.any((suffix) => host == suffix || host.endsWith('.$suffix'));
}
