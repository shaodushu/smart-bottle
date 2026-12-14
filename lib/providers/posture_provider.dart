import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/posture.dart';
import '../services/clock.dart';
import '../services/repositories/smart_bottle_repository.dart';
import '../utils/date_formats.dart';
import 'dependency_providers.dart';

@immutable
class PostureState {
  const PostureState({
    required this.day,
    required this.checking,
    required this.nextAt,
    this.lastCheckAt,
    this.lastCheckText,
  });

  final PostureDay day;
  final bool checking;
  final DateTime nextAt;

  /// 上一次点「现在抽查」的时间与结果（用于页面反馈，避免点了没反应）。
  final DateTime? lastCheckAt;
  final String? lastCheckText;

  PostureState copyWith({
    PostureDay? day,
    bool? checking,
    DateTime? nextAt,
    DateTime? lastCheckAt,
    String? lastCheckText,
  }) {
    return PostureState(
      day: day ?? this.day,
      checking: checking ?? this.checking,
      nextAt: nextAt ?? this.nextAt,
      lastCheckAt: lastCheckAt ?? this.lastCheckAt,
      lastCheckText: lastCheckText ?? this.lastCheckText,
    );
  }
}

class PostureNotifier extends StateNotifier<PostureState> {
  PostureNotifier(
    this._repository,
    this._clock,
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

  Future<String?> checkNow() async {
    if (state.checking) return '正在抽查…';
    state = state.copyWith(checking: true);
    try {
      final record = await _repository.requestPostureCheck();
      // 抽查不设冷却：不推进 nextAt，随时可以再点「现在抽查」。
      // 规则：抽查 = bridge 让 posture_lab 当场抓拍一轮并判定（约 2 秒），
      // 返回这一轮的新结果（新记录 + 新截图）；没人时返回 null。
      if (record == null) {
        state = state.copyWith(
          checking: false,
          lastCheckAt: _clock.now(),
          lastCheckText: '没检测到人',
        );
        return '没检测到人';
      }
      final label = '${record.result.label} · ${record.score} 分';
      state = state.copyWith(
        day: state.day.addRecord(record),
        checking: false,
        lastCheckAt: _clock.now(),
        lastCheckText: label,
      );
      return record.result == PostureResult.slouch ? '$label，已语音提醒' : label;
    } catch (_) {
      state = state.copyWith(
        checking: false,
        lastCheckAt: _clock.now(),
        lastCheckText: '抽查失败',
      );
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
  final initial = PostureDay.empty(dateOnly(clock.now()));
  return PostureNotifier(repository, clock, initial);
});
