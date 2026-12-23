class Plan {
  const Plan({
    required this.id,
    required this.title,
    required this.durationDays,
    required this.trafficGb,
    required this.maxDevices,
    required this.priceToman,
    required this.features,
    required this.isPopular,
    required this.isVip,
  });

  final int id;
  final String title;
  final int durationDays;
  final int trafficGb;
  final int maxDevices;
  final int priceToman;
  final List<String> features;
  final bool isPopular;
  final bool isVip;

  factory Plan.fromJson(Map<String, dynamic> json) {
    List<String> parsedFeatures = const [];
    final rawFeatures = json['features'];
    if (rawFeatures is List) {
      parsedFeatures = rawFeatures.map((e) => e.toString()).toList();
    } else if (rawFeatures is String && rawFeatures.trim().isNotEmpty) {
      // The API may return the raw JSON-encoded string as stored in the DB.
      final cleaned = rawFeatures.trim();
      if (cleaned.startsWith('[')) {
        final inner = cleaned.substring(1, cleaned.length - 1);
        parsedFeatures = inner
            .split(',')
            .map((e) => e.trim().replaceAll(RegExp(r'^"|"$'), ''))
            .where((e) => e.isNotEmpty)
            .toList();
      }
    }
    return Plan(
      id: json['id'] is int ? json['id'] as int : int.tryParse('${json['id']}') ?? 0,
      title: (json['title'] ?? '').toString(),
      durationDays: _asInt(json['durationDays']),
      trafficGb: _asInt(json['trafficGb']),
      maxDevices: _asInt(json['maxDevices']),
      priceToman: _asInt(json['priceToman']),
      features: parsedFeatures,
      isPopular: json['isPopular'] == true,
      isVip: json['isVip'] == true,
    );
  }

  static int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse('$value') ?? 0;
  }
}
