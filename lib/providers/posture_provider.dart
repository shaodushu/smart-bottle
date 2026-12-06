import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/api_config.dart';
import '../models/posture.dart';
import '../services/clock.dart';
import '../services/mock/mock_seed.dart';
import '../services/repositories/smart_bottle_repository.dart';
import '../utils/date_formats.dart';
import 'dependency_providers.dart';
import 'settings_provider.dart';

@immutable
class PostureState {
  const PostureState({
    required this.day,
    required this.checking,
    required this.nextAt,
  });

  final PostureDay day;
  final bool checking;
  final DateTime nextAt;

  PostureState copyWith({PostureDay? day, bool? checking, DateTime? nextAt}) {
    return PostureState(
      day: day ?? this.day,
      checking: checking ?? this.checking,
      nextAt: nextAt ?? this.nextAt,
    );
  }
}

class PostureNotifier extends StateNotifier<PostureState> {
  PostureNotifier(
    this._repository,
    this._clock,
    this._isDemo,
    PostureDay initialDay,
  ) : super(
        PostureState(
          day: initialDay,
          checking: false,
          nextAt: _clock.now().add(const Duration(minutes: 30)),
        ),
      );

  final SmartBottleRepository _repository;
  final Clock _clock;
  final bool Function() _isDemo;

  Future<String?> checkNow() async {
    if (state.checking) return null;
    state = state.copyWith(checking: true);
    try {
      final record = await _repository.requestPostureCheck();
      final now = _clock.now();
      final next = now.add(Duration(minutes: _isDemo() ? 1 : 30));
      if (record == null) {
        state = state.copyWith(checking: false, nextAt: next);
        return '这一轮没人，10 分钟后再看';
      }
      state = state.copyWith(
        day: state.day.addRecord(record),
        checking: false,
        nextAt: next,
      );
      return null;
    } catch (_) {
      state = state.copyWith(checking: false);
      return '抽查失败，稍后再试';
    }
  }

  void clearToday() {
    state = state.copyWith(day: PostureDay.empty(dateOnly(_clock.now())));
  }

  void replaceDay(PostureDay day) {
    state = state.copyWith(day: day);
  }
}

final postureProvider = StateNotifierProvider<PostureNotifier, PostureState>((
  ref,
) {
  final repository = ref.watch(repositoryProvider);
  final clock = ref.watch(clockProvider);
  final initial = ApiConfig.useMock
      ? MockSeed.postureToday(clock.now())
      : PostureDay.empty(dateOnly(clock.now()));
  return PostureNotifier(
    repository,
    clock,
    () => ref.read(settingsProvider).demoMode,
    initial,
  );
});
