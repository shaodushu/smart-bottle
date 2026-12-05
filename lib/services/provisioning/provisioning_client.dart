import '../../models/async_status.dart';
import '../../models/device.dart';

class WifiCredentials {
  const WifiCredentials({required this.ssid, required this.password});

  final String ssid;
  final String password;
}

abstract interface class ProvisioningClient {
  Future<Device> provision(WifiCredentials credentials);
}

class ProvisioningException implements Exception {
  const ProvisioningException(this.reason, [this.message = '']);

  final ProvisioningFailureReason reason;
  final String message;

  String get displayMessage =>
      message.isNotEmpty ? message : reason.defaultMessage;

  @override
  String toString() => 'ProvisioningException(${reason.name}): $displayMessage';
}
