import 'dart:convert';

import 'package:beshkan_vpn_client/services/app_settings.dart';
import 'package:beshkan_vpn_client/services/vpn_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mirrors the shape of what the plugin's getFullConfiguration() emits: a proxy
/// outbound plus a `freedom` and a `blackhole` outbound, and one pre-existing
/// routing rule that must stay after the rules added by applySettings.
Map<String, dynamic> sampleConfig() => {
      'log': {'loglevel': 'debug'},
      'dns': {
        'servers': ['8.8.8.8'],
      },
      'inbounds': [
        {'tag': 'socks', 'port': 10808, 'protocol': 'socks'},
      ],
      'outbounds': [
        {'tag': 'proxy', 'protocol': 'vless', 'settings': {}},
        {'tag': 'direct', 'protocol': 'freedom', 'settings': {}},
        {'tag': 'blackhole', 'protocol': 'blackhole', 'settings': {}},
      ],
      'routing': {
        'domainStrategy': 'IPIfNonMatch',
        'rules': [
          {'type': 'field', 'inboundTag': ['api'], 'outboundTag': 'api'},
        ],
      },
    };

Map<String, dynamic> apply(AppSettings settings, [Map<String, dynamic>? config]) {
  final out = VpnService.applySettings(jsonEncode(config ?? sampleConfig()), settings);
  return jsonDecode(out) as Map<String, dynamic>;
}

List<Map<String, dynamic>> rulesOf(Map<String, dynamic> config) =>
    ((config['routing'] as Map)['rules'] as List).map((r) => Map<String, dynamic>.from(r as Map)).toList();

void main() {
  const existingRule = {'type': 'field', 'inboundTag': ['api'], 'outboundTag': 'api'};

  group('VpnService.applySettings routing rules', () {
    test('defaults add no rules and keep the original domain strategy (no behaviour change)', () {
      final out = apply(AppSettings.defaults);
      expect(rulesOf(out), [existingRule]);
      expect((out['routing'] as Map)['domainStrategy'], 'IPIfNonMatch');
      expect(out['inbounds'], sampleConfig()['inbounds']);
    });

    test('LAN bypass alone bypasses private IPs and keeps existing rules after ours', () {
      final rules = rulesOf(apply(const AppSettings(bypassLan: true)));
      expect(rules, [
        {'type': 'field', 'ip': ['geoip:private'], 'outboundTag': 'direct'},
        existingRule,
      ]);
    });

    test('ir-direct adds Iranian domain rule then IP rule including geoip:ir', () {
      final rules = rulesOf(apply(const AppSettings(routing: 'ir-direct', bypassLan: true)));
      expect(rules, [
        {'type': 'field', 'domain': ['domain:ir', 'geosite:category-ir'], 'outboundTag': 'direct'},
        {'type': 'field', 'ip': ['geoip:private', 'geoip:ir'], 'outboundTag': 'direct'},
        existingRule,
      ]);
    });

    test('ir-direct without LAN bypass only lists geoip:ir', () {
      final rules = rulesOf(apply(const AppSettings(routing: 'ir-direct', bypassLan: false)));
      expect(rules[1], {'type': 'field', 'ip': ['geoip:ir'], 'outboundTag': 'direct'});
    });

    test('blockAds routes ads to the blackhole outbound first', () {
      final rules = rulesOf(apply(const AppSettings(blockAds: true)));
      expect(rules.first, {'type': 'field', 'domain': ['geosite:category-ads-all'], 'outboundTag': 'blackhole'});
      expect(rules.last, existingRule);
    });

    test('ipv6 disabled blocks ::/0 via the blackhole outbound', () {
      final rules = rulesOf(apply(const AppSettings(ipv6: false, bypassLan: true)));
      expect(rules, [
        {'type': 'field', 'ip': ['geoip:private'], 'outboundTag': 'direct'},
        {'type': 'field', 'ip': ['::/0'], 'outboundTag': 'blackhole'},
        existingRule,
      ]);
    });

    test('all options on produce rules in the documented order', () {
      final rules = rulesOf(apply(const AppSettings(routing: 'ir-direct', blockAds: true, ipv6: false)));
      expect(rules.map((r) => r['outboundTag']).toList(), ['blackhole', 'direct', 'direct', 'blackhole', 'api']);
      expect(rules[0]['domain'], ['geosite:category-ads-all']);
      expect(rules[3]['ip'], ['::/0']);
    });

    test('nothing to add leaves the rules untouched', () {
      final rules = rulesOf(apply(const AppSettings(bypassLan: false)));
      expect(rules, [existingRule]);
    });

    test('looks up tags instead of assuming them', () {
      final config = sampleConfig();
      config['outbounds'] = [
        {'tag': 'proxy', 'protocol': 'vless'},
        {'tag': 'my-direct', 'protocol': 'freedom'},
        {'tag': 'my-block', 'protocol': 'blackhole'},
      ];
      // Explicit settings so the expected rule order does not depend on the defaults; this test is about the tags.
      final rules = rulesOf(apply(const AppSettings(routing: 'all', bypassLan: true, blockAds: true, ipv6: false), config));
      expect(rules[0]['outboundTag'], 'my-block');
      expect(rules[1]['outboundTag'], 'my-direct');
      expect(rules[2]['outboundTag'], 'my-block');
    });

    test('missing blackhole outbound skips ads/IPv6 rules but keeps direct rules', () {
      final config = sampleConfig();
      (config['outbounds'] as List).removeWhere((o) => (o as Map)['protocol'] == 'blackhole');
      final rules = rulesOf(apply(const AppSettings(blockAds: true, ipv6: false, bypassLan: true), config));
      expect(rules, [
        {'type': 'field', 'ip': ['geoip:private'], 'outboundTag': 'direct'},
        existingRule,
      ]);
    });

    test('missing freedom outbound skips direct rules but keeps blocking rules', () {
      final config = sampleConfig();
      (config['outbounds'] as List).removeWhere((o) => (o as Map)['protocol'] == 'freedom');
      final rules = rulesOf(apply(const AppSettings(routing: 'ir-direct', blockAds: true), config));
      expect(rules, [
        {'type': 'field', 'domain': ['geosite:category-ads-all'], 'outboundTag': 'blackhole'},
        existingRule,
      ]);
    });

    test('routing without an existing rules list gets the new rules', () {
      final config = sampleConfig();
      (config['routing'] as Map).remove('rules');
      final rules = rulesOf(apply(const AppSettings(bypassLan: true), config));
      expect(rules, [
        {'type': 'field', 'ip': ['geoip:private'], 'outboundTag': 'direct'},
      ]);
    });

    test('other config sections are preserved', () {
      final out = apply(const AppSettings(bypassLan: true));
      final original = sampleConfig();
      expect(out['outbounds'], original['outbounds']);
      expect(out['inbounds'], original['inbounds']);
      expect(out['log'], original['log']);
    });

    test('with rules the core must not resolve every domain: strategy becomes AsIs', () {
      expect((apply(const AppSettings(bypassLan: true))['routing'] as Map)['domainStrategy'], 'AsIs');
    });

    test('domain rules switch sniffing on (route only); IP-only rules do not touch the inbound', () {
      final sniffed = ((apply(const AppSettings(routing: 'ir-direct'))['inbounds'] as List).first as Map)['sniffing'];
      expect(sniffed, {'enabled': true, 'destOverride': ['http', 'tls'], 'routeOnly': true});
      final adsOnly = ((apply(const AppSettings(blockAds: true))['inbounds'] as List).first as Map)['sniffing'];
      expect((adsOnly as Map)['enabled'], true);
      expect(((apply(const AppSettings(bypassLan: true, ipv6: false))['inbounds'] as List).first as Map).containsKey('sniffing'), false);
    });
  });

  group('VpnService.applySettings DNS', () {
    test('auto keeps the plugin default DNS', () {
      expect(apply(AppSettings.defaults)['dns'], {'servers': ['8.8.8.8']});
    });

    test('cloudflare preset replaces the DNS servers', () {
      expect(apply(const AppSettings(dns: 'cloudflare'))['dns'], {'servers': ['1.1.1.1', '1.0.0.1']});
    });

    test('google preset replaces the DNS servers', () {
      expect(apply(const AppSettings(dns: 'google'))['dns'], {'servers': ['8.8.8.8', '8.8.4.4']});
    });

    test('custom DNS keeps valid IP literals only, max three', () {
      final out = apply(const AppSettings(dns: 'custom', customDns: '9.9.9.9, not-an-ip; 149.112.112.112 1.1.1.1 8.8.8.8'));
      expect(out['dns'], {'servers': ['9.9.9.9', '149.112.112.112', '1.1.1.1']});
    });

    test('custom DNS with no valid entry keeps the plugin default', () {
      final out = apply(const AppSettings(dns: 'custom', customDns: 'dns.example.com'));
      expect(out['dns'], {'servers': ['8.8.8.8']});
    });

    test('DNS is written even when the config has no dns section', () {
      final config = sampleConfig()..remove('dns');
      expect(apply(const AppSettings(dns: 'google'), config)['dns'], {'servers': ['8.8.8.8', '8.8.4.4']});
    });
  });

  group('VpnService.applySettings fallbacks', () {
    test('invalid JSON is returned unchanged', () {
      const raw = '{not json';
      expect(VpnService.applySettings(raw, const AppSettings(blockAds: true)), raw);
    });

    test('non-object JSON is returned unchanged', () {
      const raw = '[1,2,3]';
      expect(VpnService.applySettings(raw, const AppSettings(blockAds: true)), raw);
    });

    test('missing outbounds adds no rules but still applies DNS', () {
      final config = sampleConfig()..remove('outbounds');
      final out = apply(const AppSettings(blockAds: true, dns: 'google'), config);
      expect(rulesOf(out), [existingRule]);
      expect(out['dns'], {'servers': ['8.8.8.8', '8.8.4.4']});
    });

    test('missing routing section adds no rules and does not throw', () {
      final config = sampleConfig()..remove('routing');
      final out = apply(const AppSettings(blockAds: true), config);
      expect(out.containsKey('routing'), isFalse);
    });

    test('malformed outbounds entries are ignored', () {
      final config = sampleConfig();
      config['outbounds'] = [
        'junk',
        {'protocol': 'freedom'}, // no tag
        {'tag': 'direct', 'protocol': 'freedom'},
      ];
      final rules = rulesOf(apply(const AppSettings(bypassLan: true), config));
      expect(rules.first['outboundTag'], 'direct');
    });
  });
}
