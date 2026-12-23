import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../models/app_notice.dart';
import '../models/client_session.dart';
import '../models/storefront.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class ApiService {
  ApiService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 20);

  Uri _uri(String path) {
    final base = AppConfig.apiBaseUrl.replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$base$path');
  }

  Future<ClientSession> login({
    required String username,
    required String password,
    required String deviceId,
    required String deviceModel,
  }) async {
    final response = await _client
        .post(
          _uri(AppConfig.loginPath),
          headers: const {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'username': username.trim(),
            'password': password,
            'deviceId': deviceId,
            'deviceModel': deviceModel,
            'appVersion': AppConfig.appVersion,
          }),
        )
        .timeout(_timeout);

    final data = _decode(response);
    if (response.statusCode < 200 || response.statusCode >= 300 || data['success'] != true) {
      throw ApiException(
        (data['error'] ?? 'ورود انجام نشد. نام کاربری و رمز را بررسی کنید.').toString(),
        statusCode: response.statusCode,
      );
    }
    final session = ClientSession.fromJson(data);
    if (session.token.isEmpty) throw const ApiException('سرور توکن ورود برنگرداند.');
    return session;
  }

  Future<List<VpnServer>> getServers(String token) async {
    final response = await _client
        .post(
          _uri(AppConfig.serversPath),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({'token': token}),
        )
        .timeout(_timeout);

    final data = _decode(response);
    if (response.statusCode < 200 || response.statusCode >= 300 || data['success'] != true) {
      throw ApiException(
        (data['error'] ?? 'دریافت فهرست سرورها انجام نشد.').toString(),
        statusCode: response.statusCode,
      );
    }

    final displayRows = (data['servers'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final nodeRows = (data['decryptedNodes'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final nodesById = <String, Map<String, dynamic>>{
      for (final node in nodeRows) '${node['id']}': node,
    };

    return displayRows.map((display) {
      final node = nodesById['${display['id']}'] ?? display;
      return VpnServer.fromJson(display, node);
    }).where((server) => server.uri.isNotEmpty).toList();
  }

  Future<String> resetDevice(String token) async {
    final response = await _client
        .post(
          _uri(AppConfig.resetDevicePath),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({'token': token}),
        )
        .timeout(_timeout);

    final data = _decode(response);
    if (response.statusCode < 200 || response.statusCode >= 300 || data['success'] != true) {
      throw ApiException((data['error'] ?? 'ریست شناسه دستگاه انجام نشد.').toString(), statusCode: response.statusCode);
    }
    return (data['message'] ?? 'درخواست ریست دستگاه ثبت شد.').toString();
  }

  /// Reports incremental (not cumulative) upload/download bytes used since
  /// the last report, so the server can add them to the account's total.
  ///
  /// [connected] doubles as the presence heartbeat shown in the admin panel:
  /// true while the tunnel is up, false for the final report on disconnect.
  Future<Map<String, dynamic>> reportUsage(
    String token, {
    required int uploadBytes,
    required int downloadBytes,
    bool connected = true,
  }) async {
    final response = await _client
        .post(
          _uri(AppConfig.reportUsagePath),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({'token': token, 'uploadBytes': uploadBytes, 'downloadBytes': downloadBytes, 'connected': connected}),
        )
        .timeout(_timeout);

    final data = _decode(response);
    if (response.statusCode < 200 || response.statusCode >= 300 || data['success'] != true) {
      throw ApiException((data['error'] ?? 'ثبت حجم مصرفی انجام نشد.').toString(), statusCode: response.statusCode);
    }
    return data;
  }

  /// Redeems a gift/top-up code; the server adds its days/GB to this account.
  /// Returns the response (`message`, `user` with the refreshed numbers).
  Future<Map<String, dynamic>> redeemCode(String token, String code) async {
    final response = await _client
        .post(
          _uri(AppConfig.redeemPath),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({'token': token, 'code': code.trim()}),
        )
        .timeout(_timeout);

    final data = _decode(response);
    if (response.statusCode < 200 || response.statusCode >= 300 || data['success'] != true) {
      throw ApiException((data['error'] ?? 'ثبت کد انجام نشد.').toString(), statusCode: response.statusCode);
    }
    return data;
  }

  /// Public endpoint (no auth token) with the plans and purchase link, used
  /// for the in-app "buy subscription" screen.
  Future<Storefront> getStorefront() async {
    final response = await _client
        .get(
          _uri(AppConfig.publicLandingPath),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(_timeout);

    final data = _decode(response);
    if (response.statusCode < 200 || response.statusCode >= 300 || data['success'] != true) {
      throw ApiException((data['error'] ?? 'دریافت فهرست پلن‌ها انجام نشد.').toString(), statusCode: response.statusCode);
    }
    return Storefront.fromJson(data);
  }

  /// Public endpoint with the latest-version info and the admin's broadcast
  /// message. Callers treat any failure as "nothing to show".
  Future<AppNotice> getAppNotice() async {
    final response = await _client
        .get(
          _uri(AppConfig.appConfigPath),
          headers: const {'Accept': 'application/json', 'Cache-Control': 'no-cache'},
        )
        .timeout(_timeout);

    final data = _decode(response);
    if (response.statusCode < 200 || response.statusCode >= 300 || data['success'] != true) {
      throw ApiException((data['error'] ?? 'دریافت اطلاعیه‌ها انجام نشد.').toString(), statusCode: response.statusCode);
    }
    return AppNotice.fromJson(data);
  }

  Map<String, dynamic> _decode(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      // Handled below with a safe message.
    }
    throw ApiException('پاسخ سرور قابل خواندن نیست.', statusCode: response.statusCode);
  }

  void close() => _client.close();
}
