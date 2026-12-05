import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/device.dart';
import '../services/storage/local_store.dart';
import 'dependency_providers.dart';
import 'settings_provider.dart';

class DeviceNotifier extends StateNotifier<Device> {
  DeviceNotifier(this._ref, this._store, super.initialState);

  final Ref _ref;
  final LocalStore _store;

  Future<void> bind(Device device) async {
    state = device;
    await _store.saveDevice(device);
  }

  Future<void> unbind() async {
    state = Device.demo.copyWith(paired: false, online: false);
    await _store.clearDevice();
    await _ref.read(settingsProvider.notifier).setOnboardingCompleted(false);
  }

  void setOnline(bool online) {
    state = state.copyWith(
      online: online,
      lastHeartbeatLabel: online ? '3 秒前' : '5 分钟前',
    );
  }

  void setWeight(int weightG) {
    state = state.copyWith(weightG: weightG);
  }

  Future<void> calibrate() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    state = state.copyWith(calibrationErrorG: 0.6);
  }

  Future<void> zero() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    state = state.copyWith(weightG: 0, calibrationErrorG: 1.2);
  }
}

final deviceProvider = StateNotifierProvider<DeviceNotifier, Device>((ref) {
  final store = ref.watch(localStoreProvider);
  final initial = store.loadDevice() ?? Device.demo;
  return DeviceNotifier(ref, store, initial);
});
