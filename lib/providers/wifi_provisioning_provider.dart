import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/ble/wifi_provisioner.dart';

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

class WifiProvisioningNotifier extends StateNotifier<WifiProvisioningState> {
  WifiProvisioningNotifier(this._provisioner)
    : super(const WifiProvisioningState());

  final WifiProvisioner _provisioner;

  Future<void> scan() async {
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
      state = WifiProvisioningState(
        stage: WifiProvisionStage.ready,
        devices: devices,
        selectedId: keepSelection ? state.selectedId : devices.first.id,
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
      );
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
}

final wifiProvisionerProvider = Provider<WifiProvisioner>((ref) {
  return BleWifiProvisioner();
});

final wifiProvisioningProvider =
    StateNotifierProvider.autoDispose<
      WifiProvisioningNotifier,
      WifiProvisioningState
    >((ref) {
      return WifiProvisioningNotifier(ref.read(wifiProvisionerProvider));
    });
