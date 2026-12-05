/// 真实 API 的接入点。
///
/// 当前 Demo 默认走 Mock；端口与接口契约确定后，用
/// `--dart-define=USE_MOCK=false --dart-define=API_HOST=... --dart-define=API_PORT=...`
/// 切换。真实公网 IP 不写进源码，只在 docs/ 的材料原文中。
class ApiConfig {
  const ApiConfig._();

  static const bool useMock = bool.fromEnvironment(
    'USE_MOCK',
    defaultValue: true,
  );

  static const String scheme = String.fromEnvironment(
    'API_SCHEME',
    defaultValue: 'http',
  );

  static const String host = String.fromEnvironment(
    'API_HOST',
    defaultValue: '127.0.0.1',
  );

  static const int port = int.fromEnvironment('API_PORT', defaultValue: 8080);

  static String get apiBaseUrl => '$scheme://$host:$port/api/v1';

  /// SoftAP 配网时设备热点的本地地址，和公网 API 分开配置。
  static const String provisioningBaseUrl = String.fromEnvironment(
    'PROVISIONING_BASE_URL',
    defaultValue: 'http://192.168.4.1',
  );

  static const Duration requestTimeout = Duration(seconds: 15);

  static String get bootstrap => '$apiBaseUrl/bootstrap';
  static String get drinkEvents => '$apiBaseUrl/drink/events';
  static String get posture => '$apiBaseUrl/posture';
  static String get water => '$apiBaseUrl/water';
  static String get waterMeasure => '$apiBaseUrl/water/measure';
  static String get voices => '$apiBaseUrl/voices';
  static String get reminders => '$apiBaseUrl/reminders';
}
