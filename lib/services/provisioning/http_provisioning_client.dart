import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../config/api_config.dart';
import '../../models/async_status.dart';
import '../../models/device.dart';
import 'provisioning_client.dart';

/// SoftAP 配网的真实客户端骨架。
///
/// 设备热点下通常 POST 到 `http://192.168.4.1/provision`，具体字段等
/// 固件接口确定后再补；当前 Demo 默认走 MockProvisioningClient。
class HttpProvisioningClient implements ProvisioningClient {
  HttpProvisioningClient({http.Client? client, String? baseUrl})
    : _client = client ?? http.Client(),
      _baseUrl = baseUrl ?? ApiConfig.provisioningBaseUrl;

  final http.Client _client;
  final String _baseUrl;

  @override
  Future<Device> provision(WifiCredentials credentials) async {
    try {
      final response = await _client
          .post(
            Uri.parse('$_baseUrl/provision'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'ssid': credentials.ssid,
              'password': credentials.password,
            }),
          )
          .timeout(ApiConfig.requestTimeout);
      if (response.statusCode != 200) {
        throw const ProvisioningException(
          ProvisioningFailureReason.apNotFound,
          '设备没有接受配网请求',
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return Device.fromJson(decoded);
      }
      throw const ProvisioningException(
        ProvisioningFailureReason.timeout,
        '设备返回格式不正确',
      );
    } on ProvisioningException {
      rethrow;
    } catch (_) {
      throw const ProvisioningException(
        ProvisioningFailureReason.timeout,
        '连接设备热点失败，先确认手机连着 SmartBottle 热点',
      );
    }
  }
}
