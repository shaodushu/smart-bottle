import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/async_status.dart';
import '../models/device.dart';
import '../services/api/app_api_client.dart';
import 'dependency_providers.dart';
import 'device_provider.dart';
import 'settings_provider.dart';

class PairingNotifier extends StateNotifier<ProvisioningState> {
  PairingNotifier(this._ref) : super(const ProvisioningIdle());

  final Ref _ref;

  /// 用设备 ID + 绑定码绑定到当前账号，但不直接跳转成功页。
  ///
  /// 绑定完成后还要把 WiFi 写入设备，所以“去哪一页”由调用方决定。
  /// 失败时仍写入 [ProvisioningFailure]。
  Future<bool> bindDraft(Device device, {String bindCode = ''}) async {
    if (state is ProvisioningConnecting) return false;
    state = const ProvisioningConnecting();
    try {
      final bound = await _ref
          .read(repositoryProvider)
          .bindDevice(device, ssid: device.ssid, bindCode: bindCode);
      await _ref.read(deviceProvider.notifier).bind(bound);
      await _ref.read(settingsProvider.notifier).completeOnboarding();
      state = const ProvisioningIdle();
      return true;
    } on AppApiException catch (error) {
      state = ProvisioningFailure(
        reason: ProvisioningFailureReason.timeout,
        message: error.message,
      );
      return false;
    } catch (_) {
      state = const ProvisioningFailure(
        reason: ProvisioningFailureReason.timeout,
        message: '绑定失败，检查服务端是否可达',
      );
      return false;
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
      return PairingNotifier(ref);
    });
