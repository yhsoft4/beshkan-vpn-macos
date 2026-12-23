import 'plan.dart';

class Storefront {
  const Storefront({
    required this.brandName,
    required this.supportTelegram,
    required this.purchaseTelegram,
    required this.plans,
    this.vipServerCount = 0,
    this.vipServerNames = const [],
  });

  final String brandName;
  final String supportTelegram;
  final String purchaseTelegram;
  final List<Plan> plans;

  /// Active servers only VIP plans can use (shown next to the VIP plans).
  final int vipServerCount;
  final List<String> vipServerNames;

  factory Storefront.fromJson(Map<String, dynamic> json) {
    final rawPlans = json['plans'];
    return Storefront(
      brandName: (json['brandName'] ?? 'بشکن وی‌پی‌ان').toString(),
      supportTelegram: (json['supportTelegram'] ?? '').toString(),
      purchaseTelegram: (json['purchaseTelegram'] ?? '').toString(),
      plans: rawPlans is List
          ? rawPlans.whereType<Map>().map((e) => Plan.fromJson(Map<String, dynamic>.from(e))).toList()
          : const [],
      vipServerCount: json['vipServerCount'] is num ? (json['vipServerCount'] as num).toInt() : 0,
      vipServerNames: json['vipServerNames'] is List ? (json['vipServerNames'] as List).map((e) => e.toString()).toList() : const [],
    );
  }

  /// The dedicated purchase bot/ID if the admin set one; otherwise falls
  /// back to the general support contact -- same priority as the website.
  String get purchaseUrl {
    final dedicated = _toTelegramUrl(purchaseTelegram);
    if (dedicated.isNotEmpty) return dedicated;
    return _toTelegramUrl(supportTelegram);
  }

  static String _toTelegramUrl(String value) {
    final v = value.trim();
    if (v.isEmpty) return '';
    if (v.startsWith('@')) return 'https://t.me/${v.substring(1)}';
    if (v.startsWith('https://')) return v;
    return '';
  }
}
