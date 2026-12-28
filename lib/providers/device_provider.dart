import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/device.dart';
import '../services/api/app_api_client.dart';
import '../services/repositories/smart_bottle_repository.dart';
import '../services/storage/local_store.dart';
import 'dependency_providers.dart';
import 'settings_provider.dart';

class DeviceNotifier extends StateNotifier<Device> {
  DeviceNotifier(this._ref, this._store, this._repository, super.initialState);

  final Ref _ref;
  final LocalStore _store;
  final SmartBottleRepository _repository;

  Future<void> bind(Device device) async {
    state = device;
    await _store.saveDevice(device);
  }

  Future<void> applyRemote(Device device) async {
    final previous = state;
    state = device.copyWith(paired: true);
    // 型号、固件、关联摄像头（含在线/IP/固件变化）也随设备缓存落盘，
    // 否则重启后旧缓存会让设备页/实时画面拿不到独立摄像头信息。
    if (previous.id != state.id ||
        previous.name != state.name ||
        previous.ssid != state.ssid ||
        previous.model != state.model ||
        previous.fwVersion != state.fwVersion ||
        previous.camera != state.camera) {
      await _store.saveDevice(state);
    }
  }

  Future<void> unbind() async {
    try {
      await _repository.unbindDevice();
    } catch (_) {
      // 本地解绑不能被网络失败阻塞。
    }
    state = Device.unpaired;
    await _store.clearDevice();
    await _ref.read(settingsProvider.notifier).setOnboardingCompleted(false);
  }

  /// 退出登录：只清本机状态，不再调服务端解绑（账号仍持有该设备）。
  Future<void> clearLocal() async {
    state = Device.unpaired;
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

  /// 砝码校准，成功返回 null，失败返回给用户看的错误文案。
  Future<String?> calibrate(double knownG) async {
    if (!state.online) return '设备离线，校准不可用';
    try {
      final weightG = await _repository.calibrateWeight(knownG);
      state = state.copyWith(weightG: weightG);
      return null;
    } on AppApiException catch (error) {
      return error.message;
    } catch (_) {
      return '设备没有响应，稍后再试';
    }
  }

  /// 空杯归零，成功返回 null，失败返回给用户看的错误文案。
  Future<String?> zero() async {
    if (!state.online) return '设备离线，归零不可用';
    try {
      final weightG = await _repository.tareWeight();
      state = state.copyWith(weightG: weightG);
      return null;
    } on AppApiException catch (error) {
      return error.message;
    } catch (_) {
      return '设备没有响应，稍后再试';
    }
  }
}

final deviceProvider = StateNotifierProvider<DeviceNotifier, Device>((ref) {
  final store = ref.watch(localStoreProvider);
  final repository = ref.watch(repositoryProvider);
  final cached = store.loadDevice();
  final Device initial;
  if (cached != null) {
    initial = cached.copyWith(online: false);
  } else {
    initial = Device.unpaired;
  }
  return DeviceNotifier(ref, store, repository, initial);
});
