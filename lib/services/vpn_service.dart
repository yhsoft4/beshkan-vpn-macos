import 'dart:convert';
import 'dart:io' show InternetAddress, InternetAddressType, Platform, ServerSocket, Socket;

import 'package:flutter_v2ray_client/flutter_v2ray.dart';

import '../models/client_session.dart';
import 'app_settings.dart';
import 'host_utils.dart' as host_utils;

class VpnService {
  VpnService({required this.onStateChanged, this.onTraffic, this.onDuration})
      : _v2ray = V2ray(
          onStatusChanged: (status) {
            onStateChanged(status.state.toString());
            onTraffic?.call(status.upload, status.download);
            onDuration?.call(status.duration);
          },
        );

  final void Function(String state) onStateChanged;

  /// Cumulative upload/download bytes for the current session, as reported
  /// by the core. Resets to 0 whenever a new connection starts.
  final void Function(int uploadBytes, int downloadBytes)? onTraffic;

  /// "HH:MM:SS" session duration tracked by the native core itself, not by
  /// the Flutter UI -- so it stays correct even if the app was closed and
  /// reopened while the VPN kept running in the background.
  final void Function(String duration)? onDuration;
  final V2ray _v2ray;
  bool _initialized = false;

  /// Routing / DNS preferences applied to the config on every connect.
  AppSettings settings = AppSettings.defaults;

  Future<void> initialize() async {
    if (_initialized) return;
    if (Platform.isMacOS) {
      _initialized = true;
      return;
    }
    await _v2ray.initialize(
      // The full-color launcher icon (ic_launcher/mipmap) renders as a blank
      // white square in the status bar on MIUI and other strict OEM skins --
      // notification icons must be a flat white-on-transparent silhouette.
      // ic_stat_notify is a separate, purpose-built drawable for this.
      notificationIconResourceType: 'drawable',
      notificationIconResourceName: 'ic_stat_notify',
    );
    _initialized = true;
  }

  Future<void> connect(VpnServer server, {List<String> bypassApps = const []}) async {
    await initialize();
    if (Platform.isMacOS) {
      throw Exception('هسته VPN روی macOS هنوز متصل نشده است. این بیلد برای تست رابط کاربری و حساب کاربری آماده شده است.');
    }
    if (server.uri.isEmpty) throw Exception('کانفیگ این سرور در پنل بشکن موجود نیست.');

    final parsed = V2ray.parseFromURL(server.uri);
    // The plugin's own default ('UseIp') is not a value Xray-core's routing
    // schema accepts (valid values are AsIs / IPIfNonMatch / IPOnDemand);
    // an invalid enum here can make the core reject the config outright
    // without the failure ever reaching this Dart layer, which looks
    // identical to an endless "connecting" hang. Both fields are public
    // and mutable on the parsed object, so we correct them before use.
    parsed.routing['domainStrategy'] = 'IPIfNonMatch';
    // The plugin defaults Xray-core's own logger to 'error' only, so a dial
    // attempt, handshake, or timeout during connect produces no log line at
    // all -- indistinguishable from a true hang. Raising it to 'debug' is
    // purely diagnostic (does not change connection behavior) and is what
    // lets fetchLogs() actually show what the core is doing on the next try.
    // 'debug' floods the log on heavy traffic (YouTube, Instagram) and visibly slows the tunnel, so it is
    // opt-in (Settings > detailed log); the default keeps warnings and errors.
    parsed.log['loglevel'] = settings.debugLog ? 'debug' : 'warning';
    // The bundled Xray-core build is mid-migration away from the classic
    // wsSettings.headers.Host convention toward a top-level wsSettings.host
    // field (the exact deprecation warning seen in device logs). The plugin
    // still only ever sets the old field, so on a build where the old one is
    // already ignored, a WebSocket server's Host routing silently breaks.
    // Setting both is backward compatible and fixes it either way.
    final wsSettings = parsed.streamSetting['wsSettings'];
    if (wsSettings is Map) {
      final headers = wsSettings['headers'];
      final headerHost = headers is Map ? headers['Host'] : null;
      if (headerHost is String && headerHost.isNotEmpty) {
        wsSettings['host'] = headerHost;
      }
    }
    final hasPermission = await _v2ray.requestPermission();
    if (!hasPermission) throw Exception('مجوز VPN در گوشی تأیید نشد. دوباره تلاش کنید.');

    var config = applySettings(parsed.getFullConfiguration(), settings);
    // Xray 26.7.11+ refuses plain (no TLS) VLESS/Trojan to a public address; such servers are reached through an alias.
    config = await allowPlainTransport(config);
    // The plugin's config only has a SOCKS inbound; a local HTTP one lets the app itself ask "what is my IP?" through
    // the tunnel (see IpService.lookupExit). A free port is picked so an occupied fixed port can never stop the core.
    localHttpPort = null;
    final proxyPort = await _freeLoopbackPort();
    if (proxyPort != null) config = addHttpInbound(config, proxyPort);
    localHttpPort = httpInboundPort(config);
    await _v2ray.startV2Ray(
      remark: server.name,
      config: config,
      blockedApps: bypassApps.isEmpty ? null : bypassApps,
      bypassSubnets: null,
      proxyOnly: false,
    );
  }

  /// Adds the user's routing rules and DNS to the generated Xray config (JSON).
  /// The plugin's own config has a `freedom` ("direct") and a `blackhole`
  /// outbound; their tags are looked up rather than assumed, and if anything in
  /// the structure is not what we expect the config is returned untouched, so a
  /// settings problem can never stop a connection from starting.
  static String applySettings(String rawConfig, AppSettings settings) {
    try {
      final decoded = jsonDecode(rawConfig);
      if (decoded is! Map) return rawConfig;
      final config = Map<String, dynamic>.from(decoded);

      String? tagOf(String protocol) {
        final outbounds = config['outbounds'];
        if (outbounds is! List) return null;
        for (final outbound in outbounds) {
          if (outbound is Map && outbound['protocol'] == protocol && outbound['tag'] is String) return outbound['tag'] as String;
        }
        return null;
      }

      final direct = tagOf('freedom');
      final block = tagOf('blackhole');
      final rules = <Map<String, dynamic>>[];
      if (settings.blockAds && block != null) {
        rules.add({'type': 'field', 'domain': ['geosite:category-ads-all'], 'outboundTag': block});
      }
      if (direct != null) {
        final irDirect = settings.routing == 'ir-direct';
        if (irDirect) {
          rules.add({'type': 'field', 'domain': ['domain:ir', 'geosite:category-ir'], 'outboundTag': direct});
        }
        final ips = <String>[if (settings.bypassLan) 'geoip:private', if (irDirect) 'geoip:ir'];
        if (ips.isNotEmpty) rules.add({'type': 'field', 'ip': ips, 'outboundTag': direct});
      }
      if (!settings.ipv6 && block != null) {
        rules.add({'type': 'field', 'ip': ['::/0'], 'outboundTag': block});
      }

      final routing = config['routing'];
      if (rules.isNotEmpty && routing is Map) {
        final existing = routing['rules'];
        routing['rules'] = [...rules, if (existing is List) ...existing];
        // With IPIfNonMatch the core would resolve EVERY domain just to test the IP rules, adding a DNS round
        // trip to each new connection (very visible on video / social apps). AsIs only matches IP rules for
        // destinations that already are IPs, which is all LAN bypass and geoip need.
        routing['domainStrategy'] = 'AsIs';
      }
      // Domain rules (Iran direct, ad blocking) only work if the core learns the domain from the TLS/HTTP
      // handshake; the plugin's inbound has sniffing off. routeOnly keeps the real destination address.
      if (settings.routing == 'ir-direct' || settings.blockAds) {
        final inbounds = config['inbounds'];
        if (inbounds is List) {
          for (final inbound in inbounds) {
            if (inbound is Map) inbound['sniffing'] = {'enabled': true, 'destOverride': ['http', 'tls'], 'routeOnly': true};
          }
        }
      }
      final dnsServers = settings.dnsServers();
      if (dnsServers.isNotEmpty) config['dns'] = {'servers': dnsServers};
      return jsonEncode(config);
    } catch (_) {
      return rawConfig;
    }
  }

  static const plainAlias = 'beshkan-plain';
  /// Same notion of "private" as Xray's own check (see host_utils.dart).
  static bool isPrivateHost(String address) => host_utils.isPrivateHost(address);

  /// Xray-core 26.7.11+ refuses a VLESS/Trojan outbound with neither TLS/Reality nor VLESS encryption when the server
  /// address is public. Some servers we do not control (a colleague's tunnel) only offer plain VLESS and older cores
  /// accepted them. The check only looks at the ADDRESS TEXT, so such a server is dialled under a private-looking alias
  /// that Xray's own DNS maps to the real IP (`dns.hosts`, with `domainStrategy: UseIP` so the dial uses it).
  /// Everything else -- TLS, Reality, VLESS encryption, private addresses, unresolvable names -- is returned unchanged.
  /// [resolve] returns the IPv4 address of a name (injectable for tests).
  static Future<String> allowPlainTransport(String rawConfig, {Future<String?> Function(String name)? resolve}) async {
    try {
      final decoded = jsonDecode(rawConfig);
      if (decoded is! Map) return rawConfig;
      final config = Map<String, dynamic>.from(decoded);
      final outbounds = config['outbounds'];
      if (outbounds is! List) return rawConfig;
      for (var i = 0; i < outbounds.length; i++) {
        final outbound = outbounds[i];
        if (outbound is! Map) continue;
        final protocol = outbound['protocol'];
        final settings = outbound['settings'];
        if ((protocol != 'vless' && protocol != 'trojan') || settings is! Map) continue;
        final list = protocol == 'vless' ? settings['vnext'] : settings['servers'];
        if (list is! List || list.isEmpty || list.first is! Map) continue;
        final entry = Map<String, dynamic>.from(list.first as Map);
        if (protocol == 'vless') {
          final users = entry['users'];
          final user = users is List && users.isNotEmpty && users.first is Map ? users.first as Map : const {};
          final encryption = user['encryption'];
          if (encryption != null && encryption != '' && encryption != 'none') continue;
        }
        final stream = outbound['streamSettings'] is Map ? Map<String, dynamic>.from(outbound['streamSettings'] as Map) : <String, dynamic>{};
        final security = stream['security'];
        if (security != null && security != '' && security != 'none') continue;
        final original = '${entry['address'] ?? ''}';
        if (original.isEmpty || isPrivateHost(original)) continue;

        var ip = original;
        final isIp = InternetAddress.tryParse(original) != null;
        if (!isIp) {
          final found = resolve != null ? await resolve(original) : await _resolveIpv4(original);
          if (found == null || found.isEmpty) continue;
          ip = found;
          // The alias must not leak into the Host header.
          for (final key in ['wsSettings', 'httpupgradeSettings', 'xhttpSettings']) {
            final transport = stream[key];
            if (transport is Map) {
              final copy = Map<String, dynamic>.from(transport);
              final headers = copy['headers'] is Map ? Map<String, dynamic>.from(copy['headers'] as Map) : <String, dynamic>{};
              final hasHost = ('${copy['host'] ?? ''}'.isNotEmpty) || ('${headers['Host'] ?? ''}'.isNotEmpty);
              if (!hasHost) {
                copy['host'] = original;
                if (key == 'wsSettings') copy['headers'] = {...headers, 'Host': original};
              }
              stream[key] = copy;
            }
          }
        }
        stream['sockopt'] = {
          if (stream['sockopt'] is Map) ...Map<String, dynamic>.from(stream['sockopt'] as Map),
          'domainStrategy': 'UseIP',
        };
        entry['address'] = plainAlias;
        final newList = [entry, ...list.skip(1)];
        final newSettings = Map<String, dynamic>.from(settings)..[protocol == 'vless' ? 'vnext' : 'servers'] = newList;
        outbounds[i] = Map<String, dynamic>.from(outbound)
          ..['settings'] = newSettings
          ..['streamSettings'] = stream;

        final dns = config['dns'] is Map ? Map<String, dynamic>.from(config['dns'] as Map) : <String, dynamic>{};
        final hosts = dns['hosts'] is Map ? Map<String, dynamic>.from(dns['hosts'] as Map) : <String, dynamic>{};
        hosts[plainAlias] = ip;
        dns['hosts'] = hosts;
        final servers = dns['servers'];
        if (servers is! List || servers.isEmpty) dns['servers'] = ['localhost'];
        config['dns'] = dns;
        config['outbounds'] = outbounds;
        return jsonEncode(config);
      }
    } catch (_) {}
    return rawConfig;
  }

  static Future<String?> _resolveIpv4(String name) async {
    try {
      final found = await InternetAddress.lookup(name, type: InternetAddressType.IPv4).timeout(const Duration(seconds: 6));
      return found.isEmpty ? null : found.first.address;
    } catch (_) {
      return null;
    }
  }

  /// A currently unused TCP port on the loopback interface, or null if none could be reserved.
  static Future<int?> _freeLoopbackPort() async {
    try {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      return port;
    } catch (_) {
      return null;
    }
  }

  /// Adds an HTTP inbound on 127.0.0.1:[port] to the config (unchanged if it cannot be parsed). It shares the
  /// config's routing, so requests through it leave exactly like the phone's own traffic does.
  static String addHttpInbound(String rawConfig, int port) {
    try {
      final decoded = jsonDecode(rawConfig);
      if (decoded is! Map) return rawConfig;
      final config = Map<String, dynamic>.from(decoded);
      final inbounds = config['inbounds'];
      if (inbounds is! List) return rawConfig;
      config['inbounds'] = [
        ...inbounds,
        {
          'tag': 'beshkan_http',
          'port': port,
          'listen': '127.0.0.1',
          'protocol': 'http',
          'settings': {'allowTransparent': false},
        },
      ];
      return jsonEncode(config);
    } catch (_) {
      return rawConfig;
    }
  }

  /// Port of the core's local HTTP proxy for the running connection (requests through it leave via the tunnel's
  /// server), or null when the config has none.
  int? localHttpPort;

  /// The port of the config's "http" inbound on the loopback interface, or null.
  static int? httpInboundPort(String rawConfig) {
    try {
      final decoded = jsonDecode(rawConfig);
      final inbounds = decoded is Map ? decoded['inbounds'] : null;
      if (inbounds is! List) return null;
      for (final inbound in inbounds) {
        if (inbound is Map && inbound['protocol'] == 'http') {
          final port = inbound['port'];
          final value = port is int ? port : int.tryParse('$port');
          if (value != null && value > 0 && value < 65536) return value;
        }
      }
    } catch (_) {}
    return null;
  }

  /// The host (IP or domain) the server link points at, or null if it cannot be read.
  String? serverAddress(VpnServer server) {
    try {
      final address = V2ray.parseFromURL(server.uri).address;
      return address.isEmpty ? null : address;
    } catch (_) {
      return null;
    }
  }

  Future<void> disconnect() async {
    localHttpPort = null;
    if (!_initialized) return;
    await _v2ray.stopV2Ray();
  }

  /// Raw Xray-core log lines pulled from logcat by the plugin, useful for
  /// diagnosing a connection that fails or hangs without a clear Dart-side error.
  Future<List<String>> fetchLogs() async {
    if (!_initialized) return const [];
    return _v2ray.getLogs();
  }

  Future<int> ping(VpnServer server) async {
    await initialize();
    final parsed = V2ray.parseFromURL(server.uri);
    final raw = parsed.getFullConfiguration();
    if (await allowPlainTransport(raw) != raw) {
      // A plain (no TLS) server needs the alias workaround, and the core's delay test builds its own bare instance
      // without our DNS block ("lookup beshkan-plain: no such host"), so it can never answer. Measure how long a TCP
      // connection to the server takes instead (what the Windows app does for every server).
      final endpoint = firstEndpoint(raw);
      return endpoint == null ? -1 : await tcpPing(endpoint.host, endpoint.port);
    }
    return _v2ray.getServerDelay(config: raw);
  }

  /// Host and port of the first VLESS/Trojan outbound of a config, or null.
  static ({String host, int port})? firstEndpoint(String rawConfig) {
    try {
      final decoded = jsonDecode(rawConfig);
      final outbounds = decoded is Map ? decoded['outbounds'] : null;
      if (outbounds is! List) return null;
      for (final outbound in outbounds) {
        if (outbound is! Map || (outbound['protocol'] != 'vless' && outbound['protocol'] != 'trojan')) continue;
        final settings = outbound['settings'];
        final list = settings is Map ? (outbound['protocol'] == 'vless' ? settings['vnext'] : settings['servers']) : null;
        if (list is! List || list.isEmpty || list.first is! Map) continue;
        final entry = list.first as Map;
        final port = entry['port'] is int ? entry['port'] as int : int.tryParse('${entry['port']}');
        final host = '${entry['address'] ?? ''}';
        if (host.isNotEmpty && port != null && port > 0 && port < 65536) return (host: host, port: port);
      }
    } catch (_) {}
    return null;
  }

  /// Milliseconds a TCP connection to [host]:[port] takes, or -1 if it cannot be made in [timeout].
  static Future<int> tcpPing(String host, int port, {Duration timeout = const Duration(seconds: 5)}) async {
    final watch = Stopwatch()..start();
    try {
      final socket = await Socket.connect(host, port, timeout: timeout);
      watch.stop();
      socket.destroy();
      return watch.elapsedMilliseconds < 1 ? 1 : watch.elapsedMilliseconds;
    } catch (_) {
      return -1;
    }
  }
}
