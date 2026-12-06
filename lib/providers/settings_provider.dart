import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../models/app_settings.dart';
import '../models/time_range.dart';
import '../models/voice.dart';
import '../services/repositories/smart_bottle_repository.dart';
import '../services/storage/local_store.dart';
import '../theme/app_design_mode.dart';
import 'debug_provider.dart';
import 'dependency_providers.dart';

class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier(
    this._ref,
    this._store,
    this._repository,
    super.initialState,
  );

  final Ref _ref;
  final LocalStore _store;
  final SmartBottleRepository _repository;

  Future<String?> _commit(AppSettings next) async {
    final previous = state;
    state = next;
    try {
      final forcedFailure = _ref.read(debugProvider).failSettingsWrite;
      final localOk = forcedFailure ? false : await _store.saveSettings(next);
      if (!localOk) {
        state = previous;
        return '保存失败，已恢复原值';
      }
      final saved = await _repository.saveSettings(next);
      state = saved.copyWith(
        onboardingCompleted: next.onboardingCompleted,
      );
      await _store.saveSettings(state);
      return null;
    } catch (_) {
      state = previous;
      await _store.saveSettings(previous);
      return '保存失败，已恢复原值';
    }
  }

  Future<void> applyRemote(AppSettings remote) async {
    final merged = remote.copyWith(
      onboardingCompleted: state.onboardingCompleted,
    );
    state = merged;
    await _store.saveSettings(merged);
  }

  Future<String?> setDesignMode(AppDesignMode mode) {
    return _commit(state.copyWith(designMode: mode));
  }

  Future<String?> completeOnboarding() {
    return setOnboardingCompleted(true);
  }

  Future<String?> setOnboardingCompleted(bool value) async {
    final next = state.copyWith(onboardingCompleted: value);
    state = next;
    final ok = await _store.saveSettings(next);
    if (!ok) {
      state = state.copyWith(onboardingCompleted: !value);
      return '保存失败，已恢复原值';
    }
    return null;
  }

  Future<String?> setDrinkGoal(int value) {
    final error = AppSettings.validateDrinkGoal(value);
    if (error != null) return Future.value(error);
    return _commit(state.copyWith(drinkGoal: value));
  }

  Future<String?> setDrinkReminderMinutes(int value) {
    final error = AppSettings.validateDrinkReminderMinutes(value);
    if (error != null) return Future.value(error);
    return _commit(state.copyWith(drinkReminderMinutes: value));
  }

  Future<String?> setPostureReminderRounds(int value) {
    final error = AppSettings.validatePostureReminderRounds(value);
    if (error != null) return Future.value(error);
    return _commit(state.copyWith(postureReminderRounds: value));
  }

  Future<String?> setReminderEnabled(VoiceScene scene, bool enabled) {
    return _commit(state.withReminderEnabled(scene, enabled));
  }

  Future<String?> setWindows(VoiceScene scene, List<TimeRange> windows) {
    final merged = mergeTimeRanges(windows);
    final error = AppSettings.validateWindows(merged);
    if (error != null) return Future.value(error);
    return _commit(state.withWindows(scene, merged));
  }

  Future<String?> setDndRange(TimeRange? range) {
    if (range != null && !range.isValid) {
      return Future.value('免打扰时段开始时间必须早于结束时间');
    }
    return _commit(state.copyWith(dndRange: range));
  }

  Future<String?> setWaterThresholds(int low, int high) {
    final error = AppSettings.validateWaterThresholds(low, high);
    if (error != null) return Future.value(error);
    return _commit(state.copyWith(waterLow: low, waterHigh: high));
  }

  Future<String?> setDemoMode(bool value) {
    return _commit(state.copyWith(demoMode: value));
  }

  Future<String?> setMuted(bool value) {
    return _commit(state.copyWith(muted: value));
  }

  Future<String?> setVolume(int value) {
    final clamped = value.clamp(0, 100);
    return _commit(state.copyWith(volume: clamped));
  }
}

final settingsProvider = StateNotifierProvider<SettingsNotifier, AppSettings>((
  ref,
) {
  final store = ref.watch(localStoreProvider);
  final repository = ref.watch(repositoryProvider);
  var initial = store.loadSettings();
  if (AppConfig.startTheme == 'minimal') {
    initial = initial.copyWith(designMode: AppDesignMode.minimal);
  }
  return SettingsNotifier(ref, store, repository, initial);
});
