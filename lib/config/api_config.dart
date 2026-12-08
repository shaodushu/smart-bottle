/// 真实 API 的接入点。
///
/// 当前 Demo 默认走 Mock；联调时用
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

  static const String mqttWsOverride = String.fromEnvironment('MQTT_WS_URL');

  /// 开发便利：直接指定已绑定设备，跳过设备选择。
  static const String presetDeviceId = String.fromEnvironment('API_DEVICE_ID');

  /// 开发便利：真实模式下自动绑定 `API_DEVICE_ID` 时使用的绑定码。
  static const String bindCode = String.fromEnvironment('API_BIND_CODE');

  static String get apiBaseUrl => '$scheme://$host:$port/api/v1';

  static String get mqttWsUrl {
    if (mqttWsOverride.isNotEmpty) return mqttWsOverride;
    final wsScheme = scheme == 'https' ? 'wss' : 'ws';
    return '$wsScheme://$host:$port/mqtt';
  }

  /// SoftAP 配网时设备热点的本地地址，和公网 API 分开配置。
  static const String provisioningBaseUrl = String.fromEnvironment(
    'PROVISIONING_BASE_URL',
    defaultValue: 'http://192.168.4.1',
  );

  static const Duration requestTimeout = Duration(seconds: 15);

  static String get authLogin => '$apiBaseUrl/app/auth/login';
  static String get authRegister => '$apiBaseUrl/app/auth/register';
  static String get authLogout => '$apiBaseUrl/app/auth/logout';
  static String get authEmailCode => '$apiBaseUrl/app/auth/email-code';
  static String get authPassword => '$apiBaseUrl/app/auth/password';
  static String get authPasswordReset => '$apiBaseUrl/app/auth/password/reset';
  static String get authMe => '$apiBaseUrl/app/auth/me';
  static String device(String id) => '$apiBaseUrl/app/devices/$id';
  static String get devices => '$apiBaseUrl/app/devices';
  static String get deviceBind => '$apiBaseUrl/app/devices/bind';
  static String get bootstrap => '$apiBaseUrl/app/bootstrap';
  static String get settings => '$apiBaseUrl/app/settings';
  static String get drinkDays => '$apiBaseUrl/app/drink/days';
  static String get water => '$apiBaseUrl/app/water';
  static String get waterMeasure => '$apiBaseUrl/app/water/measure';
  static String get posture => '$apiBaseUrl/app/posture';
  static String get postureCheck => '$apiBaseUrl/app/posture/check';
  static String get reminders => '$apiBaseUrl/app/reminders';
  static String get voices => '$apiBaseUrl/app/voices';
  static String get voiceSelect => '$apiBaseUrl/app/voices/select';
  static String get voiceReset => '$apiBaseUrl/app/voices/reset';
  static String voiceById(String id) => '$apiBaseUrl/app/voices/$id';
}
