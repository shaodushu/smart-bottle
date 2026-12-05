class AppConfig {
  const AppConfig._();

  static const String appName = '喝一杯水';
  static const String appSubtitle = '桌面健康助手';

  /// 开发验收用：跳过首开配网页，直接进首页。
  /// `flutter run --dart-define=SKIP_ONBOARDING=true`
  static const bool skipOnboarding = bool.fromEnvironment(
    'SKIP_ONBOARDING',
    defaultValue: false,
  );

  /// 开发验收用：指定启动路由，例如 `/drink`、`/settings`。
  static const String startRoute = String.fromEnvironment(
    'START_ROUTE',
    defaultValue: '',
  );

  /// 开发验收用：`minimal` 以极简视觉启动，便于截图对比。
  static const String startTheme = String.fromEnvironment(
    'START_THEME',
    defaultValue: '',
  );

  static const int drinkDailyCap = 8;
  static const int postureDailyCap = 10;
  static const int reminderCooldownMinutes = 30;
  static const int retentionDays = 30;
  static const int voiceMaxPerScene = 5;
  static const int voiceTextMaxLength = 60;

  static const Duration measureTimeout = Duration(seconds: 15);
  static const Duration mockMeasureSuccess = Duration(seconds: 3);
  static const Duration mockProvisioning = Duration(milliseconds: 2500);
  static const Duration mockVoiceReview = Duration(milliseconds: 1200);
  static const Duration mockVoicePreview = Duration(seconds: 3);
  static const Duration mockPostureCheck = Duration(milliseconds: 1500);
  static const Duration mockCalibration = Duration(seconds: 1);

  static const double contentMaxWidth = 430;
}
