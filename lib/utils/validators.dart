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

/// 设备 ID 规则：3–64 位小写字母、数字、下划线或中划线，首字符为字母/数字。
final RegExp deviceIdPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{2,63}$');

/// 设备 ID 格式不合法时的统一提示。
const String deviceIdFormatHint = '设备 ID 需为 3–64 位小写字母、数字、下划线或中划线';

/// 规范化并校验设备 ID：去空白、转小写；不合法返回 null。
String? normalizeDeviceId(String raw) {
  final id = raw.trim().toLowerCase();
  return deviceIdPattern.hasMatch(id) ? id : null;
}
