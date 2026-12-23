/// Update availability info published by the admin panel.
class UpdateInfo {
  const UpdateInfo({
    required this.latestVersion,
    required this.downloadUrl,
    required this.notes,
    required this.force,
  });

  final String latestVersion;
  final String downloadUrl;
  final String notes;
  final bool force;

  factory UpdateInfo.fromJson(Map<String, dynamic> json) => UpdateInfo(
        latestVersion: (json['latestVersion'] ?? '').toString().trim(),
        downloadUrl: (json['downloadUrl'] ?? '').toString().trim(),
        notes: (json['notes'] ?? '').toString().trim(),
        force: json['force'] == true,
      );

  /// An update is only offered when there is somewhere to download it from.
  bool isAvailableFor(String currentVersion) =>
      downloadUrl.isNotEmpty && latestVersion.isNotEmpty && compareVersions(latestVersion, currentVersion) > 0;
}

/// A broadcast message the admin wants every user to see once.
class AppMessage {
  const AppMessage({
    required this.id,
    required this.title,
    required this.text,
    required this.url,
    required this.buttonLabel,
  });

  final int id;
  final String title;
  final String text;
  final String url;
  final String buttonLabel;

  factory AppMessage.fromJson(Map<String, dynamic> json) => AppMessage(
        id: (json['id'] is num) ? (json['id'] as num).toInt() : int.tryParse('${json['id']}') ?? 0,
        title: (json['title'] ?? '').toString().trim(),
        text: (json['text'] ?? '').toString().trim(),
        url: (json['url'] ?? '').toString().trim(),
        buttonLabel: (json['buttonLabel'] ?? '').toString().trim(),
      );
}

class AppNotice {
  const AppNotice({required this.update, required this.message});

  final UpdateInfo update;
  final AppMessage? message;

  factory AppNotice.fromJson(Map<String, dynamic> json) {
    final rawUpdate = json['update'];
    final rawMessage = json['message'];
    return AppNotice(
      update: UpdateInfo.fromJson(rawUpdate is Map ? Map<String, dynamic>.from(rawUpdate) : const {}),
      message: rawMessage is Map ? AppMessage.fromJson(Map<String, dynamic>.from(rawMessage)) : null,
    );
  }
}

/// Numeric dotted-version compare ("1.10.0" > "1.9.3"). Non-numeric
/// fragments (e.g. a "+build" suffix or "-beta") are ignored.
int compareVersions(String a, String b) {
  List<int> parse(String v) => v
      .split('+')
      .first
      .split('.')
      .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
      .toList();
  final left = parse(a);
  final right = parse(b);
  final length = left.length > right.length ? left.length : right.length;
  for (var i = 0; i < length; i++) {
    final l = i < left.length ? left[i] : 0;
    final r = i < right.length ? right[i] : 0;
    if (l != r) return l > r ? 1 : -1;
  }
  return 0;
}
