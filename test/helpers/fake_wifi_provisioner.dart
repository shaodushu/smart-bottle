import 'package:smart_bottle/services/ble/wifi_provisioner.dart';

/// 测试用 BLE 配网替身：不碰真实蓝牙。
///
/// [infoJson] 模拟设备 BLE info 特征返回的 JSON（按 BLE remoteId 索引），
/// `identify` 会走真实的 [ProvisioningIdentity.fromInfoJson] 解析与校验；
/// 没有对应条目时抛出与读不到 device_id 相同的明确错误。
class FakeWifiProvisioner implements WifiProvisioner {
  FakeWifiProvisioner({
    this.devices = const [],
    this.infoJson = const {},
    this.scanFailure,
    this.provisionFailure,
    this.identifyFailure,
  });

  final List<ProvisioningDevice> devices;
  final Map<String, Map<String, dynamic>> infoJson;
  final String? scanFailure;
  final String? provisionFailure;
  final String? identifyFailure;
  final calls = <({String deviceId, String ssid, String password})>[];
  final identifyCalls = <String>[];
  int scanCalls = 0;

  @override
  Future<List<ProvisioningDevice>> scan({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    scanCalls += 1;
    if (scanFailure != null) throw WifiProvisionException(scanFailure!);
    return devices;
  }

  @override
  Future<ProvisioningIdentity> identify(ProvisioningDevice device) async {
    identifyCalls.add(device.id);
    if (identifyFailure != null) {
      throw WifiProvisionException(identifyFailure!);
    }
    final json = infoJson[device.id];
    if (json == null) {
      throw const WifiProvisionException(
        ProvisioningIdentity.missingDeviceIdMessage,
      );
    }
    return ProvisioningIdentity.fromInfoJson(json);
  }

  @override
  Future<void> provision({
    required ProvisioningDevice device,
    required String ssid,
    required String password,
    String apiBase = '',
    String mqttUri = '',
  }) async {
    if (provisionFailure != null) {
      throw WifiProvisionException(provisionFailure!);
    }
    calls.add((deviceId: device.id, ssid: ssid, password: password));
  }
}
