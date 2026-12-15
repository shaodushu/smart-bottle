import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/api_config.dart';
import '../models/app_snapshot.dart';
import '../models/device.dart';
import '../services/repositories/api_smart_bottle_repository.dart';
import 'auth_provider.dart';
import 'dependency_providers.dart';
import 'device_provider.dart';
import 'drink_provider.dart';
import 'posture_provider.dart';
import 'reminder_provider.dart';
import 'settings_provider.dart';
import 'user_provider.dart';
import 'voice_providers.dart';
import 'water_provider.dart';

@immutable
class BootstrapState {
  const BootstrapState({this.loading = false, this.error, this.serverTime});

  final bool loading;
  final String? error;
  final DateTime? serverTime;

  BootstrapState copyWith({
    bool? loading,
    String? error,
    DateTime? serverTime,
  }) {
    return BootstrapState(
      loading: loading ?? this.loading,
      error: error,
      serverTime: serverTime ?? this.serverTime,
    );
  }
}

class BootstrapNotifier extends StateNotifier<BootstrapState> {
  BootstrapNotifier(this._ref) : super(const BootstrapState());

  final Ref _ref;

  Future<bool> refresh() async {
    // 未登录时不发请求：缓存的 token 过期后，启动阶段会拿空 token 反复打
    // `/app/bootstrap` 并刷出 “未登录或登录已过期”，路由本身也会拦到登录页。
    if (!_ref.read(authProvider).isLoggedIn) return false;
    final repository = _ref.read(repositoryProvider);
    var device = _ref.read(deviceProvider);
    if (!device.paired && ApiConfig.presetDeviceId.isNotEmpty) {
      try {
        final stub = Device(
          id: ApiConfig.presetDeviceId,
          name: ApiConfig.presetDeviceId,
          online: false,
          weightG: 0,
          lastHeartbeatLabel: '—',
          signal: '—',
          calibrationErrorG: 0,
          ssid: '',
          paired: false,
        );
        final bound = await repository.bindDevice(
          stub,
          ssid: '',
          bindCode: ApiConfig.bindCode,
        );
        await _ref.read(deviceProvider.notifier).bind(bound);
        await _ref.read(settingsProvider.notifier).completeOnboarding();
        device = bound;
      } catch (error) {
        debugPrint('bootstrap: preset bind failed $error');
        state = BootstrapState(loading: false, error: error.toString());
        return false;
      }
    }
    if (!device.paired && _ref.read(authProvider).isLoggedIn) {
      // 换手机/重装后本机没有绑定记录，但账号名下已有设备：自动接回第一台
      // （服务端开启配网自动绑定时 claim-auto 对已绑定设备是幂等的）。
      try {
        final options = await repository.listDevices();
        if (options.isNotEmpty) {
          final adopted = await repository.claimAuto(options.first.id);
          await _ref.read(deviceProvider.notifier).bind(adopted);
          await _ref.read(settingsProvider.notifier).completeOnboarding();
          device = adopted;
        }
      } catch (error) {
        debugPrint('bootstrap: adopt bound device failed $error');
      }
    }
    if (!device.paired || device.id.isEmpty) return false;
    if (repository is ApiSmartBottleRepository &&
        (repository.deviceId == null || repository.deviceId!.isEmpty)) {
      return false;
    }
    if (state.loading) return false;
    state = state.copyWith(loading: true, error: null);
    try {
      final snapshot = await repository.loadSnapshot();
      await _apply(snapshot);
      state = BootstrapState(
        loading: false,
        serverTime: snapshot.serverTime ?? DateTime.now().toUtc(),
      );
      return true;
    } catch (error) {
      debugPrint('bootstrap: load failed $error');
      _ref.read(deviceProvider.notifier).setOnline(false);
      state = BootstrapState(
        loading: false,
        error: error.toString(),
        serverTime: state.serverTime,
      );
      return false;
    }
  }

  Future<void> _apply(AppSnapshot snapshot) async {
    await _ref.read(settingsProvider.notifier).applyRemote(snapshot.settings);
    await _ref.read(deviceProvider.notifier).applyRemote(snapshot.device);
    _ref.read(drinkProvider.notifier).replaceDays(snapshot.drinkDays);
    _ref.read(postureProvider.notifier).replaceDay(snapshot.postureToday);
    _ref.read(waterProvider.notifier).replaceReadings(snapshot.waterReadings);
    _ref.read(reminderProvider.notifier).refresh(snapshot.reminder);
    await _ref
        .read(voiceLibraryProvider.notifier)
        .applyLibrary(snapshot.voices);
    _ref.read(userProvider.notifier).setUser(snapshot.user);
  }

  void reset() {
    state = const BootstrapState();
  }
}

final bootstrapProvider =
    StateNotifierProvider<BootstrapNotifier, BootstrapState>((ref) {
      final notifier = BootstrapNotifier(ref);
      ref.listen<Device>(deviceProvider, (previous, next) {
        final becameBound =
            next.paired &&
            next.id.isNotEmpty &&
            (previous == null || previous.id != next.id || !previous.paired);
        if (becameBound) {
          notifier.refresh();
        }
      });
      final initial = ref.read(deviceProvider);
      if ((initial.paired && initial.id.isNotEmpty) ||
          ApiConfig.presetDeviceId.isNotEmpty ||
          ref.read(authProvider).isLoggedIn) {
        Future.microtask(() {
          notifier.refresh();
        });
      }
      return notifier;
    });
