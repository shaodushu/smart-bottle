import '../config/app_config.dart';

String? validateSsid(String value) {
  final ssid = value.trim();
  if (ssid.isEmpty) return '请填写 Wi-Fi 名称';
  if (ssid.toUpperCase().contains('5G')) return '只支持 2.4G Wi-Fi，5G 那一路连不上';
  return null;
}

String? validateWifiPassword(String value) {
  if (value.length < 8) return 'Wi-Fi 密码至少 8 位';
  return null;
}

String? validateVoiceText(String value) {
  if (value.trim().isEmpty) return '先写一句话';
  if (value.runes.length > AppConfig.voiceTextMaxLength) {
    return '最多 ${AppConfig.voiceTextMaxLength} 个字';
  }
  return null;
}
