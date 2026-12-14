import 'package:smart_bottle/services/ble/wifi_provisioner.dart';

/// 测试用 BLE 配网替身：不碰真实蓝牙。
class FakeWifiProvisioner implements WifiProvisioner {
  FakeWifiProvisioner({
    this.devices = const [],
    this.scanFailure,
    this.provisionFailure,
  });

  final List<ProvisioningDevice> devices;
  final String? scanFailure;
  final String? provisionFailure;
  final calls = <({String deviceId, String ssid, String password})>[];

  @override
  Future<List<ProvisioningDevice>> scan({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (scanFailure != null) throw WifiProvisionException(scanFailure!);
    return devices;
  }

  @override
  Future<void> provision({
    required ProvisioningDevice device,
    required String ssid,
    required String password,
  }) async {
    if (provisionFailure != null) {
      throw WifiProvisionException(provisionFailure!);
    }
    calls.add((deviceId: device.id, ssid: ssid, password: password));
  }
}
