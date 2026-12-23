class ClientSession {
  const ClientSession({
    required this.token,
    required this.user,
    this.system = const {},
  });

  final String token;
  final Map<String, dynamic> user;
  final Map<String, dynamic> system;

  /// Android package names (e.g. Iranian bank apps) the admin has marked to
  /// bypass the VPN tunnel entirely, so they keep working over the device's
  /// normal connection instead of routing through a foreign exit IP.
  List<String> get bypassApps {
    final raw = system['bypassApps'];
    if (raw is List) return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    return const [];
  }

  factory ClientSession.fromJson(Map<String, dynamic> json) {
    return ClientSession(
      token: (json['token'] ?? '').toString(),
      user: Map<String, dynamic>.from(json['user'] as Map? ?? const {}),
      system: Map<String, dynamic>.from(json['system'] as Map? ?? const {}),
    );
  }

  Map<String, dynamic> toJson() => {
        'token': token,
        'user': user,
        'system': system,
      };
}

/// Whole days left on the subscription, counted from the expiry date against the phone's clock (rounded up, like
/// the server does). The `daysRemaining` number in the saved login is only a snapshot from the moment of login and
/// would stay frozen for days, so it is just the fallback when no usable expiry date is known.
int subscriptionDaysLeft(Map<String, dynamic> user, {DateTime? now}) {
  final expire = DateTime.tryParse('${user['expireDate'] ?? ''}');
  if (expire == null) {
    final stored = user['daysRemaining'];
    final days = stored is num ? stored.round() : int.tryParse('$stored') ?? 0;
    return days < 0 ? 0 : days;
  }
  final seconds = expire.difference(now ?? DateTime.now()).inSeconds;
  return seconds <= 0 ? 0 : (seconds / 86400).ceil();
}

class VpnServer {
  const VpnServer({
    required this.id,
    required this.name,
    required this.flag,
    required this.countryCode,
    required this.city,
    required this.protocol,
    required this.transport,
    required this.pingMs,
    required this.uri,
    this.isVip = false,
    this.isVipPlus = false,
    this.isBackup = false,
    this.loadPercentage = 0,
    this.badge = '',
  });

  final int id;
  final String name;
  final String flag;
  final String countryCode;
  final String city;
  final String protocol;
  final String transport;
  final int pingMs;
  final String uri;
  final bool isVip;

  /// Only offered to VIP+ users (the top level, e.g. routes for a national-internet situation).
  final bool isVipPlus;

  /// A regular server: neither a backup route nor a VIP / VIP+ one. Only these decide whether a backup route is needed.
  bool get isRegular => !isBackup && !isVip && !isVipPlus;

  /// Short icon / text shown after the name (set per server in the panel; e.g. an open lock for a server without encryption).
  final String badge;

  /// A backup route (e.g. the paid CDN): listed only while no regular server answers.
  final bool isBackup;
  final int loadPercentage;

  factory VpnServer.fromJson(Map<String, dynamic> display, Map<String, dynamic> node) {
    final rawId = display['id'] ?? node['id'];
    return VpnServer(
      id: rawId is int ? rawId : int.tryParse('$rawId') ?? 0,
      name: (display['name'] ?? node['name'] ?? 'سرور بشکن').toString(),
      flag: (display['flagEmoji'] ?? node['flagEmoji'] ?? '🌐').toString(),
      countryCode: (display['countryCode'] ?? node['countryCode'] ?? '').toString(),
      city: (display['city'] ?? node['city'] ?? '').toString(),
      protocol: (display['protocol'] ?? node['protocol'] ?? 'VLESS').toString(),
      transport: (display['transport'] ?? node['transport'] ?? '').toString(),
      pingMs: _asInt(display['pingMs'] ?? node['pingMs']),
      isVip: display['isVip'] == true || node['isVip'] == true,
      isVipPlus: display['isVipPlus'] == true || node['isVipPlus'] == true,
      isBackup: display['isBackup'] == true || node['isBackup'] == true,
      loadPercentage: _asInt(display['loadPercentage'] ?? node['loadPercentage']),
      badge: '${display['badge'] ?? node['badge'] ?? ''}'.trim(),
      uri: (node['rawUri'] ?? display['rawUri'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'flag': flag,
        'countryCode': countryCode,
        'city': city,
        'protocol': protocol,
        'transport': transport,
        'pingMs': pingMs,
        'uri': uri,
        'isVip': isVip,
        'isVipPlus': isVipPlus,
        'isBackup': isBackup,
        'loadPercentage': loadPercentage,
        'badge': badge,
      };

  /// Rebuilds a server saved by [toJson] (the on-phone cache of the last server list).
  factory VpnServer.fromCacheJson(Map<String, dynamic> json) => VpnServer(
        id: _asInt(json['id']),
        name: (json['name'] ?? 'سرور بشکن').toString(),
        flag: (json['flag'] ?? '🌐').toString(),
        countryCode: (json['countryCode'] ?? '').toString(),
        city: (json['city'] ?? '').toString(),
        protocol: (json['protocol'] ?? 'VLESS').toString(),
        transport: (json['transport'] ?? '').toString(),
        pingMs: _asInt(json['pingMs']),
        uri: (json['uri'] ?? '').toString(),
        isVip: json['isVip'] == true,
        isVipPlus: json['isVipPlus'] == true,
        isBackup: json['isBackup'] == true,
        loadPercentage: _asInt(json['loadPercentage']),
        badge: (json['badge'] ?? '').toString(),
      );

  static int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse('$value') ?? 0;
  }
}
