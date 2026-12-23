import 'dart:convert';
import 'dart:io';

import 'package:beshkan_vpn_client/models/client_session.dart';
import 'package:beshkan_vpn_client/services/vpn_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mirrors what the plugin's getFullConfiguration() emits for a VLESS server.
Map<String, dynamic> vless({String address = 'vip2.example.com', String security = 'none', String encryption = 'none', Map<String, dynamic>? ws}) => {
      'dns': {
        'servers': ['1.1.1.1'],
      },
      'outbounds': [
        {
          'tag': 'proxy',
          'protocol': 'vless',
          'settings': {
            'vnext': [
              {
                'address': address,
                'port': 2086,
                'users': [
                  {'id': '25e77766-1bf2-41af-a686-36105c85899f', 'encryption': encryption, 'level': 8},
                ],
              },
            ],
          },
          'streamSettings': {
            'network': 'ws',
            'security': security,
            'wsSettings': ws ?? {'path': '/', 'headers': {}},
          },
        },
        {'tag': 'direct', 'protocol': 'freedom', 'settings': {}},
      ],
    };

Future<Map<String, dynamic>> run(Map<String, dynamic> config, {String? ip = '185.143.234.132'}) async {
  final out = await VpnService.allowPlainTransport(jsonEncode(config), resolve: (name) async => ip);
  return jsonDecode(out) as Map<String, dynamic>;
}

Map entryOf(Map<String, dynamic> config) => (((config['outbounds'] as List).first as Map)['settings'] as Map)['vnext'][0] as Map;

void main() {
  test('private addresses are recognised like Xray does', () {
    for (final a in ['10.1.2.3', '192.168.1.5', '172.20.0.1', '127.0.0.1', '100.64.1.1', 'localhost', 'x.lan', 'nas.local', 'box', 'a.test']) {
      expect(VpnService.isPrivateHost(a), true, reason: a);
    }
    for (final a in ['8.8.8.8', '172.32.0.1', 'example.com', 'vip2.pedrammobile.com', '185.143.234.132']) {
      expect(VpnService.isPrivateHost(a), false, reason: a);
    }
  });

  test('a plain public domain server is dialled through the alias mapped to its IP, with the Host header kept', () async {
    final out = await run(vless());
    expect(entryOf(out)['address'], VpnService.plainAlias);
    expect(entryOf(out)['port'], 2086);
    expect(((out['dns'] as Map)['hosts'] as Map)[VpnService.plainAlias], '185.143.234.132');
    expect((out['dns'] as Map)['servers'], ['1.1.1.1'], reason: 'the existing DNS servers stay');
    final stream = ((out['outbounds'] as List).first as Map)['streamSettings'] as Map;
    expect((stream['sockopt'] as Map)['domainStrategy'], 'UseIP');
    expect((stream['wsSettings'] as Map)['host'], 'vip2.example.com');
    expect(((stream['wsSettings'] as Map)['headers'] as Map)['Host'], 'vip2.example.com');
  });

  test('a Host header already in the config is not overwritten', () async {
    final out = await run(vless(ws: {'path': '/', 'host': 'front.example.com', 'headers': {'Host': 'front.example.com'}}));
    final ws = (((out['outbounds'] as List).first as Map)['streamSettings'] as Map)['wsSettings'] as Map;
    expect(ws['host'], 'front.example.com');
  });

  test('a plain IP server needs no lookup', () async {
    final out = await VpnService.allowPlainTransport(jsonEncode(vless(address: '8.8.8.8')), resolve: (_) async => fail('no lookup expected'));
    final config = jsonDecode(out) as Map<String, dynamic>;
    expect(entryOf(config)['address'], VpnService.plainAlias);
    expect(((config['dns'] as Map)['hosts'] as Map)[VpnService.plainAlias], '8.8.8.8');
  });

  test('servers that do not need it come back exactly as they were', () async {
    for (final config in [
      vless(security: 'tls'),
      vless(security: 'reality'),
      vless(encryption: 'mlkem768x25519plus.native.0rtt.ABC'),
      vless(address: '192.168.1.5'),
      vless(address: 'nas.local'),
    ]) {
      final raw = jsonEncode(config);
      expect(await VpnService.allowPlainTransport(raw, resolve: (_) async => fail('no lookup expected')), raw);
    }
  });

  test('a name that cannot be resolved leaves the config untouched', () async {
    final raw = jsonEncode(vless());
    expect(await VpnService.allowPlainTransport(raw, resolve: (_) async => null), raw);
    expect(await VpnService.allowPlainTransport('not json'), 'not json');
  });

  test('the endpoint of a config is read for the TCP ping of plain servers', () {
    final endpoint = VpnService.firstEndpoint(jsonEncode(vless(address: 'vip2.example.com')));
    expect(endpoint?.host, 'vip2.example.com');
    expect(endpoint?.port, 2086);
    expect(VpnService.firstEndpoint('{"outbounds":[{"protocol":"freedom"}]}'), isNull);
    expect(VpnService.firstEndpoint('not json'), isNull);
  });

  test('tcpPing measures a reachable port and answers -1 for a closed one', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    try {
      expect(await VpnService.tcpPing('127.0.0.1', server.port), greaterThan(0));
    } finally {
      await server.close();
    }
    expect(await VpnService.tcpPing('127.0.0.1', server.port, timeout: const Duration(seconds: 2)), -1);
  });

  test('the badge comes from the server list and survives the on-phone cache', () {
    final server = VpnServer.fromJson({'id': 1, 'name': 'x', 'badge': '  \u{1F513}  '}, {'rawUri': 'vless://a@b:1'});
    expect(server.badge, '\u{1F513}');
    expect(VpnServer.fromCacheJson(server.toJson()).badge, '\u{1F513}');
    expect(VpnServer.fromJson({'id': 2, 'name': 'y'}, {'rawUri': 'vless://a@b:1'}).badge, '', reason: 'no badge from an older server');
  });
}
