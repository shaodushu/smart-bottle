import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/api_config.dart';
import '../models/device.dart';
import '../models/posture.dart';
import '../models/remote_state.dart';
import '../services/realtime/app_mqtt_client.dart';
import 'auth_provider.dart';
import 'bootstrap_provider.dart';
import 'device_provider.dart';
import 'drink_provider.dart';
import 'posture_provider.dart';
import 'reminder_provider.dart';
import 'water_provider.dart';

class RealtimeService {
  RealtimeService(this._ref);

  final Ref _ref;
  AppMqttClient? _client;
  StreamSubscription<RemoteState>? _stateSub;
  StreamSubscription<bool>? _connectionSub;
  Timer? _fallbackTimer;
  String? _deviceId;
  bool _connected = false;
  int _fallbackFailures = 0;
  DateTime? _baseServerTime;
  DateTime? _lastStateTs;
  bool _disposed = false;

  void sync(Device device, BootstrapState bootstrap) {
    if (_disposed) return;
    final credentials = _ref.read(authProvider).mqtt;
    if (!device.paired ||
        device.id.isEmpty ||
        (bootstrap.loading && bootstrap.serverTime == null)) {
      if (!device.paired || device.id.isEmpty) _stop();
      return;
    }
    _baseServerTime = bootstrap.serverTime ?? _baseServerTime;
    if (credentials == null || !credentials.isUsable) {
      // 没有 MQTT 凭证（旧缓存会话 / MQTT 未开启）：用轮询兜底，避免界面不刷新。
      _stop();
      _fallbackTimer = Timer.periodic(
        const Duration(seconds: 8),
        (_) => _fallbackTick(),
      );
      return;
    }
    if (_client != null &&
        _deviceId == device.id &&
        _client!.url == ApiConfig.realtimeUrl(credentials.url) &&
        _client!.topicPrefix == credentials.topicPrefix) {
      return;
    }
    _stop();
    _deviceId = device.id;
    final client = AppMqttClient(deviceId: device.id, credentials: credentials);
    _client = client;
    _stateSub = client.states.listen(_applyState);
    _connectionSub = client.connection.listen((connected) {
      _connected = connected;
      if (connected) {
        _fallbackFailures = 0;
      }
    });
    _fallbackTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _fallbackTick(),
    );
    client.connect();
  }

  Future<void> _fallbackTick() async {
    if (_disposed || _connected) return;
    final ok = await _ref.read(bootstrapProvider.notifier).refresh();
    if (ok) {
      _fallbackFailures = 0;
    } else {
      _fallbackFailures += 1;
      if (_fallbackFailures >= 3) {
        _ref.read(deviceProvider.notifier).setOnline(false);
      }
    }
  }

  void _applyState(RemoteState state) {
    if (_disposed) return;
    if (_lastStateTs != null && state.ts.isBefore(_lastStateTs!)) return;
    final base = _baseServerTime;
    if (base != null && state.ts.isBefore(base)) return;
    _lastStateTs = state.ts;
    _connected = true;
    _ref.read(deviceProvider.notifier).applyRemote(state.device);
    _ref.read(waterProvider.notifier).replaceReadings(state.waterReadings);
    final date = DateTime.tryParse(state.todayDate) ?? DateTime.now();
    _ref.read(drinkProvider.notifier).replaceToday(date, state.drinkEvents);
    _ref
        .read(postureProvider.notifier)
        .replaceDay(PostureDay(date: date, records: state.postureRecords));
    _ref.read(reminderProvider.notifier).refresh(state.reminder);
  }

  void _stop() {
    _stateSub?.cancel();
    _connectionSub?.cancel();
    _fallbackTimer?.cancel();
    _stateSub = null;
    _connectionSub = null;
    _fallbackTimer = null;
    _connected = false;
    final client = _client;
    _client = null;
    _deviceId = null;
    client?.dispose();
  }

  Future<void> dispose() async {
    _disposed = true;
    _stop();
  }
}

/// 由根组件 watch 后启动；设备/引导/登录状态变化时自动重连。
final realtimeProvider = Provider<RealtimeService>((ref) {
  final service = RealtimeService(ref);
  final hosts = ApiConfig.hostChanges.listen((_) {
    service.sync(ref.read(deviceProvider), ref.read(bootstrapProvider));
  });
  ref.onDispose(() {
    hosts.cancel();
    service.dispose();
  });
  ref.listen<Device>(deviceProvider, (previous, next) {
    service.sync(next, ref.read(bootstrapProvider));
  });
  ref.listen<BootstrapState>(bootstrapProvider, (previous, next) {
    service.sync(ref.read(deviceProvider), next);
  });
  ref.listen<AuthState>(authProvider, (previous, next) {
    service.sync(ref.read(deviceProvider), ref.read(bootstrapProvider));
  });
  service.sync(ref.read(deviceProvider), ref.read(bootstrapProvider));
  return service;
});
