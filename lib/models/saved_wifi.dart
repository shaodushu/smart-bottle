/// 服务端按账号加密保存的 WiFi 配置（GET/PUT /app/wifi/saved）。
class SavedWifiConfig {
  const SavedWifiConfig({
    required this.ssid,
    required this.password,
    this.updatedAt,
  });

  final String ssid;
  final String password;
  final DateTime? updatedAt;

  factory SavedWifiConfig.fromApiJson(Map<String, dynamic> json) {
    return SavedWifiConfig(
      ssid: (json['ssid'] ?? '').toString(),
      password: (json['password'] ?? '').toString(),
      updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()),
    );
  }
}
