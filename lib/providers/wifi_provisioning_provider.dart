import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/ble/wifi_provisioner.dart';
import 'dependency_providers.dart';

enum WifiProvisionStage { idle, scanning, ready, writing, success, failure }

class WifiProvisioningState {
  const WifiProvisioningState({
    this.stage = WifiProvisionStage.idle,
    this.devices = const [],
    this.selectedId,
    this.error,
  });

  final WifiProvisionStage stage;
  final List<ProvisioningDevice> devices;
  final String? selectedId;
  final String? error;

  bool get scanning => stage == WifiProvisionStage.scanning;
  bool get writing => stage == WifiProvisionStage.writing;

  ProvisioningDevice? get selected {
    for (final device in devices) {
      if (device.id == selectedId) return device;
    }
    return null;
  }

  WifiProvisioningState copyWith({
    WifiProvisionStage? stage,
    List<ProvisioningDevice>? devices,
    String? selectedId,
    bool clearSelected = false,
    String? error,
    bool clearError = false,
  }) {
    return WifiProvisioningState(
      stage: stage ?? this.stage,
      devices: devices ?? this.devices,
      selectedId: clearSelected ? null : (selectedId ?? this.selectedId),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

typedef WifiConfigPersist =
    Future<void> Function({required String ssid, required String password});

class WifiProvisioningNotifier extends StateNotifier<WifiProvisioningState> {
  WifiProvisioningNotifier(this._provisioner, {this.persistWifi})
    : super(const WifiProvisioningState());

  final WifiProvisioner _provisioner;
  final WifiConfigPersist? persistWifi;

  /// 扫描附近配网设备。
  ///
  /// [preferId] 为刚刚在添加设备页识别到的 BLE 设备 ID（remoteId）；命中时
  /// 自动选中它，未命中则沿用原逻辑（保留当前选择，否则选信号最强的第一台）。
  Future<void> scan({String? preferId}) async {
    if (state.scanning || state.writing) return;
    state = state.copyWith(
      stage: WifiProvisionStage.scanning,
      clearError: true,
    );
    try {
      final devices = await _provisioner.scan();
      if (!mounted) return;
      if (devices.isEmpty) {
        state = WifiProvisioningState(
          stage: WifiProvisionStage.failure,
          error: '没找到附近的设备。确认设备已上电，并靠近手机后重试。',
        );
        return;
      }
      final keepSelection =
          state.selectedId != null &&
          devices.any((device) => device.id == state.selectedId);
      final preferred = _findPreferred(devices, preferId);
      state = WifiProvisioningState(
        stage: WifiProvisionStage.ready,
        devices: devices,
        selectedId:
            preferred?.id ??
            (keepSelection ? state.selectedId : devices.first.id),
      );
    } on WifiProvisionException catch (error) {
      if (!mounted) return;
      state = WifiProvisioningState(
        stage: WifiProvisionStage.failure,
        error: error.message,
      );
    } catch (_) {
      if (!mounted) return;
      state = WifiProvisioningState(
        stage: WifiProvisionStage.failure,
        error: '搜索设备失败，请重试',
      );
    }
  }

  void select(String id) {
    if (state.writing) return;
    state = state.copyWith(selectedId: id);
  }

  Future<bool> provision({
    required String ssid,
    required String password,
    String apiBase = '',
    String mqttUri = '',
  }) async {
    final device = state.selected;
    if (device == null) {
      state = state.copyWith(error: '请先选择要配网的设备');
      return false;
    }
    final name = ssid.trim();
    if (name.isEmpty) {
      state = state.copyWith(error: '请填写 WiFi 名称');
      return false;
    }
    state = state.copyWith(stage: WifiProvisionStage.writing, clearError: true);
    try {
      await _provisioner.provision(
        device: device,
        ssid: name,
        password: password,
        apiBase: apiBase,
        mqttUri: mqttUri,
      );
      // Store an encrypted copy under the signed-in account. A server save
      // failure must not make the already-written device look like a failure.
      final persist = persistWifi;
      if (persist != null) {
        try {
          await persist(ssid: name, password: password);
        } catch (_) {
          // Best effort; the device is already rebooting with the new WiFi.
        }
      }
      if (!mounted) return false;
      state = state.copyWith(stage: WifiProvisionStage.success);
      return true;
    } on WifiProvisionException catch (error) {
      if (!mounted) return false;
      state = state.copyWith(
        stage: WifiProvisionStage.failure,
        error: error.message,
      );
      return false;
    } catch (_) {
      if (!mounted) return false;
      state = state.copyWith(
        stage: WifiProvisionStage.failure,
        error: '写入 WiFi 失败，请靠近设备后重试',
      );
      return false;
    }
  }

  void reset() {
    state = const WifiProvisioningState();
  }

  ProvisioningDevice? _findPreferred(
    List<ProvisioningDevice> devices,
    String? preferId,
  ) {
    final target = preferId?.trim().toLowerCase() ?? '';
    if (target.isEmpty) return null;
    for (final device in devices) {
      if (device.id.trim().toLowerCase() == target) return device;
    }
    return null;
  }
}

final wifiProvisionerProvider = Provider<WifiProvisioner>((ref) {
  return BleWifiProvisioner();
});

/// Saves the WiFi credential through the current account's encrypted vault.
final wifiConfigPersistProvider = Provider<WifiConfigPersist>((ref) {
  final client = ref.read(apiClientProvider);
  return ({required String ssid, required String password}) async {
    await client.saveWifiConfig(ssid: ssid, password: password);
  };
});

final wifiProvisioningProvider =
    StateNotifierProvider.autoDispose<
      WifiProvisioningNotifier,
      WifiProvisioningState
    >((ref) {
      return WifiProvisioningNotifier(
        ref.read(wifiProvisionerProvider),
        persistWifi: ref.read(wifiConfigPersistProvider),
      );
    });
