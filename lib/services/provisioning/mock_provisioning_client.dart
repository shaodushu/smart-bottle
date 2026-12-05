import '../../config/app_config.dart';
import '../../models/async_status.dart';
import '../../models/device.dart';
import 'provisioning_client.dart';

class MockProvisioningClient implements ProvisioningClient {
  const MockProvisioningClient({this.delay = AppConfig.mockProvisioning});

  final Duration delay;

  @override
  Future<Device> provision(WifiCredentials credentials) async {
    await Future<void>.delayed(delay);
    if (credentials.ssid.toUpperCase().contains('5G')) {
      throw const ProvisioningException(
        ProvisioningFailureReason.unsupportedBand,
      );
    }
    return Device.demo.copyWith(
      ssid: credentials.ssid,
      paired: true,
      online: true,
    );
  }
}
