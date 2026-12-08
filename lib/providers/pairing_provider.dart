import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../models/async_status.dart';
import '../models/device.dart';
import '../services/api/app_api_client.dart';
import '../services/provisioning/provisioning_client.dart';
import 'debug_provider.dart';
import 'dependency_providers.dart';
import 'device_provider.dart';
import 'settings_provider.dart';

class PairingNotifier extends StateNotifier<ProvisioningState> {
  PairingNotifier(this._ref, this._client) : super(const ProvisioningIdle());

  final Ref _ref;
  final ProvisioningClient _client;

  Future<void> connect(WifiCredentials credentials) async {
    if (state is ProvisioningConnecting) return;
    state = const ProvisioningConnecting();

    if (_ref.read(debugProvider).forcePairingFailure) {
      await Future<void>.delayed(AppConfig.mockProvisioning);
      state = const ProvisioningFailure(
        reason: ProvisioningFailureReason.timeout,
        message: '演示模式强制失败：设备没有响应',
      );
      return;
    }

    try {
      final device = await _client.provision(credentials);
      await _ref.read(deviceProvider.notifier).bind(device);
      await _ref.read(settingsProvider.notifier).completeOnboarding();
      state = ProvisioningSuccess(device);
    } on ProvisioningException catch (error) {
      state = ProvisioningFailure(
        reason: error.reason,
        message: error.displayMessage,
      );
    } catch (_) {
      state = const ProvisioningFailure(
        reason: ProvisioningFailureReason.timeout,
      );
    }
  }

  /// API 模式：用设备 ID + 绑定码绑定到当前账号。
  Future<void> bindExisting(Device device, {String bindCode = ''}) async {
    if (state is ProvisioningConnecting) return;
    state = const ProvisioningConnecting();
    try {
      final bound = await _ref
          .read(repositoryProvider)
          .bindDevice(device, ssid: device.ssid, bindCode: bindCode);
      await _ref.read(deviceProvider.notifier).bind(bound);
      await _ref.read(settingsProvider.notifier).completeOnboarding();
      state = ProvisioningSuccess(bound);
    } on AppApiException catch (error) {
      state = ProvisioningFailure(
        reason: ProvisioningFailureReason.timeout,
        message: error.message,
      );
    } catch (_) {
      state = const ProvisioningFailure(
        reason: ProvisioningFailureReason.timeout,
        message: '绑定失败，检查服务端是否可达',
      );
    }
  }

  void reenterPairing() {
    state = const ProvisioningIdle();
  }

  void reset() {
    state = const ProvisioningIdle();
  }
}

final pairingProvider =
    StateNotifierProvider<PairingNotifier, ProvisioningState>((ref) {
      return PairingNotifier(ref, ref.watch(provisioningClientProvider));
    });
