import 'dart:io' show Platform;

import 'package:android_id/android_id.dart';
import 'package:device_info_plus/device_info_plus.dart';

class DeviceHelper {
  DeviceHelper._();

  static const AndroidId _androidId = AndroidId();
  static final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();

  static Future<String> id() async {
    if (Platform.isAndroid) {
      final value = await _androidId.getId();
      if (value == null || value.trim().isEmpty) {
        throw Exception('Android ID در این گوشی قابل دریافت نیست.');
      }
      return 'BSHKN-ANDROID-${value.trim()}';
    }
    if (Platform.isMacOS) {
      final info = await _deviceInfo.macOsInfo;
      final guid = info.systemGUID?.trim();
      final fallback = info.computerName.trim().replaceAll(' ', '_');
      final identifier = (guid != null && guid.isNotEmpty) ? guid : fallback;
      if (identifier.isEmpty) {
        throw Exception('شناسه دستگاه مک قابل دریافت نیست.');
      }
      return 'BSHKN-MACOS-$identifier';
    }
    return 'BSHKN-DESKTOP-UNKNOWN';
  }

  static Future<String> model() async {
    if (Platform.isAndroid) {
      final info = await _deviceInfo.androidInfo;
      return '${info.manufacturer} ${info.model}'.trim();
    }
    if (Platform.isMacOS) {
      final info = await _deviceInfo.macOsInfo;
      return 'Apple ${info.model}'.trim();
    }
    return 'Desktop';
  }
}
