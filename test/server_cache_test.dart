import 'package:flutter_test/flutter_test.dart';

import 'package:beshkan_vpn_client/models/client_session.dart';

void main() {
  test('a cached server comes back exactly as it was saved', () {
    const server = VpnServer(
      id: 7,
      name: 'آلمان',
      flag: '🇩🇪',
      countryCode: 'DE',
      city: 'Falkenstein',
      protocol: 'VLESS',
      transport: 'grpc',
      pingMs: 42,
      uri: 'vless://uuid@host:2087?type=grpc#x',
      isVip: true,
      isBackup: true,
      loadPercentage: 12,
    );
    final back = VpnServer.fromCacheJson(server.toJson());
    expect(back.id, 7);
    expect(back.name, 'آلمان');
    expect(back.uri, server.uri);
    expect(back.isVip, true);
    expect(back.isBackup, true);
    expect(back.transport, 'grpc');
    expect(back.loadPercentage, 12);
  });

  test('a damaged cache entry degrades to defaults instead of throwing', () {
    final back = VpnServer.fromCacheJson({'id': '9', 'uri': 'vless://a@b:1'});
    expect(back.id, 9);
    expect(back.pingMs, 0);
    expect(back.flag, '🌐');
  });
}
