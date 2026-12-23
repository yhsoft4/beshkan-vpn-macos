import 'package:flutter_test/flutter_test.dart';

import 'package:beshkan_vpn_client/models/client_session.dart';
import 'package:beshkan_vpn_client/services/vpn_service.dart';

void main() {
  final now = DateTime.utc(2026, 10, 18, 12);

  test('days left follow the expiry date, not the number saved at login', () {
    final user = {'expireDate': '2026-10-28T12:00:00Z', 'daysRemaining': 99};
    expect(subscriptionDaysLeft(user, now: now), 10);
    // three days later the same saved login shows seven days
    expect(subscriptionDaysLeft(user, now: now.add(const Duration(days: 3))), 7);
  });

  test('a part of a day still counts as a day; an expired account is 0, never negative', () {
    expect(subscriptionDaysLeft({'expireDate': '2026-10-18T13:00:00Z'}, now: now), 1);
    expect(subscriptionDaysLeft({'expireDate': '2026-10-18T12:00:00Z'}, now: now), 0);
    expect(subscriptionDaysLeft({'expireDate': '2026-10-01T00:00:00Z', 'daysRemaining': 5}, now: now), 0);
  });

  test('without a usable expiry date the saved number is the fallback', () {
    expect(subscriptionDaysLeft({'daysRemaining': 12}, now: now), 12);
    expect(subscriptionDaysLeft({'daysRemaining': '8'}, now: now), 8);
    expect(subscriptionDaysLeft({'expireDate': 'garbage', 'daysRemaining': 4}, now: now), 4);
    expect(subscriptionDaysLeft({'daysRemaining': -3}, now: now), 0);
    expect(subscriptionDaysLeft(<String, dynamic>{}, now: now), 0);
  });

  test('the local HTTP proxy port is read from the config', () {
    const config = '{"inbounds":[{"protocol":"socks","port":10808},{"protocol":"http","port":10809}]}';
    expect(VpnService.httpInboundPort(config), 10809);
    expect(VpnService.httpInboundPort('{"inbounds":[{"protocol":"socks","port":10808}]}'), isNull);
    expect(VpnService.httpInboundPort('{"inbounds":[{"protocol":"http","port":"8118"}]}'), 8118);
    expect(VpnService.httpInboundPort('not json'), isNull);
  });

  test('an HTTP inbound is added next to the SOCKS one and can be found again', () {
    const config = '{"inbounds":[{"protocol":"socks","port":10807,"listen":"127.0.0.1"}],"outbounds":[]}';
    final out = VpnService.addHttpInbound(config, 45678);
    expect(VpnService.httpInboundPort(out), 45678);
    expect(out, contains('"protocol":"socks"'));
    expect(out, contains('"listen":"127.0.0.1"'));
    expect(VpnService.addHttpInbound('not json', 1), 'not json');
    expect(VpnService.addHttpInbound('{"outbounds":[]}', 1), '{"outbounds":[]}');
  });

  test('only a regular server counts for hiding the backup: VIP, VIP+ and backup servers do not', () {
    VpnServer make({bool vip = false, bool plus = false, bool backup = false}) => VpnServer(
          id: 1,
          name: 'x',
          flag: '',
          countryCode: '',
          city: '',
          protocol: 'VLESS',
          transport: '',
          pingMs: 0,
          uri: 'vless://a@b:1',
          isVip: vip,
          isVipPlus: plus,
          isBackup: backup,
        );
    expect(make().isRegular, true);
    expect(make(vip: true).isRegular, false);
    expect(make(plus: true).isRegular, false);
    expect(make(backup: true).isRegular, false);
    expect(VpnServer.fromCacheJson(make(plus: true).toJson()).isVipPlus, true);
  });
}
