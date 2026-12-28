import 'dart:convert';

/// 设备与 App 之间的 BLE 配网约定。
///
/// 设备端实现见 `tools/hardware_lab/firmware/smart-bottle-s3/sketch.ino`：
/// App 分片写入 ASCII 行（`SSID:<ssid>\nPASS:<password>\n`），设备保存到 NVS
/// 后把状态特征值置为 `saved` 并重启。
class ProvisioningProtocol {
  const ProvisioningProtocol._();

  static const String serviceUuid = '6f2a0001-7a3c-4e2b-9c5d-1a2b3c4d5e6f';
  static const String dataUuid = '6f2a0002-7a3c-4e2b-9c5d-1a2b3c4d5e6f';
  static const String statusUuid = '6f2a0003-7a3c-4e2b-9c5d-1a2b3c4d5e6f';
  static const String infoUuid = '6f2a0004-7a3c-4e2b-9c5d-1a2b3c4d5e6f';

  static const String statusSaved = 'saved';
  static const String statusErrorPrefix = 'error';

  /// 默认 MTU 下 BLE 单次写最多 20 字节；取 20 是为了不需要先协商 MTU。
  static const int minChunkSize = 20;
  static const int maxChunkSize = 180;

  /// `API:` / `MQTT:` are optional. They are appended after PASS so older
  /// firmware (which only knows SSID/PASS) still saves the WiFi first; newer
  /// firmware updates the server endpoints in the same BLE session.
  static String buildPayload({
    required String ssid,
    required String password,
    String apiBase = '',
    String mqttUri = '',
  }) {
    final buffer = StringBuffer('SSID:$ssid\nPASS:$password\n');
    if (apiBase.trim().isNotEmpty) buffer.write('API:${apiBase.trim()}\n');
    if (mqttUri.trim().isNotEmpty) buffer.write('MQTT:${mqttUri.trim()}\n');
    return buffer.toString();
  }

  static int chunkSizeForMtu(int mtu) {
    if (mtu <= 3) return minChunkSize;
    return (mtu - 3).clamp(minChunkSize, maxChunkSize);
  }

  static List<List<int>> chunkPayload(String payload, {required int mtu}) {
    final bytes = utf8.encode(payload);
    final size = chunkSizeForMtu(mtu);
    final chunks = <List<int>>[];
    for (var offset = 0; offset < bytes.length; offset += size) {
      final end = (offset + size < bytes.length) ? offset + size : bytes.length;
      chunks.add(bytes.sublist(offset, end));
    }
    return chunks;
  }

  static String decodeStatus(List<int> value) => utf8.decode(value).trim();

  /// 解析 BLE info 特征（UTF-8 JSON 文本）。
  static String decodeInfo(List<int> value) => utf8.decode(value).trim();
}
