class AppConfig {
  AppConfig._();

  static const String appName = 'بشکن وی‌پی‌ان';
  static const String appVersion = '1.9.5';
  static const String apiBaseUrl = String.fromEnvironment(
    'BESHKAN_API_BASE_URL',
    defaultValue: 'https://beshkan.projebesaz.com',
  );
  static const String loginPath = '/api/v1/client/login';
  static const String serversPath = '/api/v1/client/servers';
  static const String resetDevicePath = '/api/v1/client/reset-device';
  static const String reportUsagePath = '/api/v1/client/report-usage';
  static const String redeemPath = '/api/v1/client/redeem';
  static const String publicLandingPath = '/api/v1/public/landing';
  static const String appConfigPath = '/api/v1/public/app-config';
  static const String supportTelegram = '@BeshkanVPN_Support';
}
