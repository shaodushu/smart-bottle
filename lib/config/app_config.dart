class AppConfig {
  const AppConfig._();

  static const String appName = '喝一杯水';
  static const String appSubtitle = '桌面健康助手';

  static const int drinkDailyCap = 8;
  static const int postureDailyCap = 10;
  static const int reminderCooldownMinutes = 30;
  static const int retentionDays = 30;
  static const int voiceMaxPerScene = 5;
  static const int voiceTextMaxLength = 60;

  static const Duration measureTimeout = Duration(seconds: 15);

  static const double contentMaxWidth = 430;
}
