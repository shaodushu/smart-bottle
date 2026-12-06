import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/api_config.dart';
import '../models/async_status.dart';
import '../models/water.dart';
import '../services/mock/mock_seed.dart';
import '../services/repositories/smart_bottle_repository.dart';
import 'debug_provider.dart';
import 'dependency_providers.dart';
import 'device_provider.dart';
import 'settings_provider.dart';

@immutable
class WaterState {
  const WaterState({
    required this.readings,
    required this.measureState,
    required this.totalMeasurements,
  });

  final List<WaterReading> readings;
  final WaterMeasureState measureState;
  final int totalMeasurements;

  WaterReading? get current => readings.isEmpty ? null : readings.first;

  WaterState copyWith({
    List<WaterReading>? readings,
    WaterMeasureState? measureState,
    int? totalMeasurements,
  }) {
    return WaterState(
      readings: readings ?? this.readings,
      measureState: measureState ?? this.measureState,
      totalMeasurements: totalMeasurements ?? this.totalMeasurements,
    );
  }
}

class WaterNotifier extends StateNotifier<WaterState> {
  WaterNotifier(this._ref, this._repository, List<WaterReading> initial)
    : super(
        WaterState(
          readings: initial,
          measureState: const WaterMeasureIdle(),
          totalMeasurements: initial.length,
        ),
      );

  final Ref _ref;
  final SmartBottleRepository _repository;
  Timer? _timer;
  int _requestId = 0;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<String?> measure() async {
    if (state.measureState.isBusy) return null;
    final debug = _ref.read(debugProvider);
    if (debug.forceOffline || !_ref.read(deviceProvider).online) {
      state = state.copyWith(measureState: const WaterMeasureOffline());
      return '设备离线，测不了';
    }

    final requestId = ++_requestId;
    _timer?.cancel();
    state = state.copyWith(
      measureState: const WaterMeasureMeasuring(secondsLeft: 15, progress: 0),
    );

    if (debug.forceMeasureTimeout) {
      _timer = Timer(const Duration(seconds: 3), () {
        if (requestId != _requestId) return;
        state = state.copyWith(measureState: const WaterMeasureTimeout());
      });
      return null;
    }

    if (debug.forceMeasureInvalid) {
      _timer = Timer(const Duration(seconds: 3), () {
        if (requestId != _requestId) return;
        state = state.copyWith(measureState: const WaterMeasureInvalid());
      });
      return null;
    }

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (requestId != _requestId) {
        timer.cancel();
        return;
      }
      final elapsed = timer.tick;
      if (elapsed >= 15) {
        timer.cancel();
        state = state.copyWith(measureState: const WaterMeasureTimeout());
        return;
      }
      state = state.copyWith(
        measureState: WaterMeasureMeasuring(
          secondsLeft: 15 - elapsed,
          progress: elapsed / 15,
        ),
      );
    });

    try {
      final settings = _ref.read(settingsProvider);
      final reading = await _repository.measureWater(
        low: settings.waterLow,
        high: settings.waterHigh,
      );
      if (requestId != _requestId) return null;
      _timer?.cancel();
      final readings = [reading, ...state.readings].take(6).toList();
      state = state.copyWith(
        readings: readings,
        measureState: WaterMeasureSuccess(reading),
        totalMeasurements: state.totalMeasurements + 1,
      );
      return null;
    } catch (_) {
      if (requestId != _requestId) return null;
      _timer?.cancel();
      state = state.copyWith(measureState: const WaterMeasureTimeout());
      return '设备没有响应，靠近一点再试';
    }
  }

  void replaceReadings(List<WaterReading> readings) {
    final seen = <String>{};
    final deduped = <WaterReading>[];
    for (final reading in readings) {
      final key = '${reading.time.toIso8601String()}|${reading.ppm}';
      if (seen.add(key)) deduped.add(reading);
    }
    state = state.copyWith(
      readings: deduped.take(6).toList(),
      totalMeasurements: state.totalMeasurements < deduped.length
          ? deduped.length
          : state.totalMeasurements,
    );
  }

  void reset() {
    _requestId++;
    _timer?.cancel();
    state = state.copyWith(measureState: const WaterMeasureIdle());
  }

  void clearToday() {
    _requestId++;
    _timer?.cancel();
    state = WaterState(
      readings: const [],
      measureState: const WaterMeasureIdle(),
      totalMeasurements: 0,
    );
  }
}

final waterProvider = StateNotifierProvider<WaterNotifier, WaterState>((ref) {
  final repository = ref.watch(repositoryProvider);
  final clock = ref.watch(clockProvider);
  final initial = ApiConfig.useMock
      ? MockSeed.waterReadings(clock.now())
      : const <WaterReading>[];
  return WaterNotifier(ref, repository, initial);
});
