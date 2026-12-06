import 'package:flutter/foundation.dart';

import 'time_range.dart';

@immutable
class ReminderSummary {
  const ReminderSummary({
    required this.todayCount,
    required this.lastAtLabel,
    required this.lastSceneLabel,
    required this.nextAtLabel,
  });

  final int todayCount;
  final String lastAtLabel;
  final String lastSceneLabel;
  final String nextAtLabel;

  ReminderSummary copyWith({
    int? todayCount,
    String? lastAtLabel,
    String? lastSceneLabel,
    String? nextAtLabel,
  }) {
    return ReminderSummary(
      todayCount: todayCount ?? this.todayCount,
      lastAtLabel: lastAtLabel ?? this.lastAtLabel,
      lastSceneLabel: lastSceneLabel ?? this.lastSceneLabel,
      nextAtLabel: nextAtLabel ?? this.nextAtLabel,
    );
  }

  factory ReminderSummary.fromApiJson(Map<String, dynamic> json) {
    return ReminderSummary(
      todayCount: (json['today_count'] as num?)?.toInt() ?? 0,
      lastAtLabel: json['last_at_label'] as String? ?? '—',
      lastSceneLabel: json['last_scene_label'] as String? ?? '—',
      nextAtLabel: json['next_at_label'] as String? ?? '—',
    );
  }
}

enum ReminderGateResult {
  allowed,
  sceneOff,
  muted,
  outsideWindow,
  doNotDisturb,
  dailyCapReached,
  coolingDown,
}

class ReminderGateInput {
  const ReminderGateInput({
    required this.sceneEnabled,
    required this.muted,
    required this.nowMinute,
    required this.windows,
    required this.dndRange,
    required this.todayCount,
    required this.dailyCap,
    required this.lastSpokenAt,
    required this.now,
  });

  final bool sceneEnabled;
  final bool muted;
  final int nowMinute;
  final List<TimeRange> windows;
  final TimeRange? dndRange;
  final int todayCount;
  final int dailyCap;
  final DateTime? lastSpokenAt;
  final DateTime now;
}

/// 五道闸的纯函数版本，供页面展示与单测使用。
ReminderGateResult evaluateReminderGate(ReminderGateInput input) {
  if (!input.sceneEnabled) return ReminderGateResult.sceneOff;
  if (input.muted) return ReminderGateResult.muted;
  final inWindow = input.windows.any(
    (window) => window.contains(input.nowMinute),
  );
  if (!inWindow) return ReminderGateResult.outsideWindow;
  if (input.dndRange?.contains(input.nowMinute) ?? false) {
    return ReminderGateResult.doNotDisturb;
  }
  if (input.todayCount >= input.dailyCap) {
    return ReminderGateResult.dailyCapReached;
  }
  final last = input.lastSpokenAt;
  if (last != null && input.now.difference(last).inMinutes < 30) {
    return ReminderGateResult.coolingDown;
  }
  return ReminderGateResult.allowed;
}
