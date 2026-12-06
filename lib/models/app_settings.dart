import 'package:flutter/foundation.dart';

import '../theme/app_design_mode.dart';
import 'time_range.dart';
import 'voice.dart';

@immutable
class AppSettings {
  const AppSettings({
    this.designMode = AppDesignMode.vibe,
    this.onboardingCompleted = false,
    this.drinkGoal = 8,
    this.drinkReminderMinutes = 60,
    this.postureReminderRounds = 2,
    this.drinkReminderEnabled = true,
    this.postureReminderEnabled = true,
    this.drinkWindows = const [
      TimeRange(startMinute: 9 * 60, endMinute: 21 * 60),
    ],
    this.postureWindows = const [
      TimeRange(startMinute: 9 * 60, endMinute: 21 * 60),
    ],
    this.dndRange,
    this.waterLow = 300,
    this.waterHigh = 500,
    this.demoMode = false,
    this.muted = false,
    this.volume = 60,
  });

  static const Object _unset = Object();

  final AppDesignMode designMode;
  final bool onboardingCompleted;
  final int drinkGoal;
  final int drinkReminderMinutes;
  final int postureReminderRounds;
  final bool drinkReminderEnabled;
  final bool postureReminderEnabled;
  final List<TimeRange> drinkWindows;
  final List<TimeRange> postureWindows;
  final TimeRange? dndRange;
  final int waterLow;
  final int waterHigh;
  final bool demoMode;
  final bool muted;
  final int volume;

  int get effectiveDrinkReminderMinutes => demoMode ? 2 : drinkReminderMinutes;

  int get effectivePostureIntervalMinutes => demoMode ? 1 : 30;

  int get effectivePostureRetrySeconds => demoMode ? 10 : 10 * 60;

  bool reminderEnabledFor(VoiceScene scene) =>
      scene == VoiceScene.drink ? drinkReminderEnabled : postureReminderEnabled;

  List<TimeRange> windowsFor(VoiceScene scene) =>
      scene == VoiceScene.drink ? drinkWindows : postureWindows;

  AppSettings withReminderEnabled(VoiceScene scene, bool enabled) {
    if (scene == VoiceScene.drink) {
      return copyWith(drinkReminderEnabled: enabled);
    }
    return copyWith(postureReminderEnabled: enabled);
  }

  AppSettings withWindows(VoiceScene scene, List<TimeRange> windows) {
    if (scene == VoiceScene.drink) {
      return copyWith(drinkWindows: windows);
    }
    return copyWith(postureWindows: windows);
  }

  AppSettings copyWith({
    AppDesignMode? designMode,
    bool? onboardingCompleted,
    int? drinkGoal,
    int? drinkReminderMinutes,
    int? postureReminderRounds,
    bool? drinkReminderEnabled,
    bool? postureReminderEnabled,
    List<TimeRange>? drinkWindows,
    List<TimeRange>? postureWindows,
    Object? dndRange = _unset,
    int? waterLow,
    int? waterHigh,
    bool? demoMode,
    bool? muted,
    int? volume,
  }) {
    return AppSettings(
      designMode: designMode ?? this.designMode,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      drinkGoal: drinkGoal ?? this.drinkGoal,
      drinkReminderMinutes: drinkReminderMinutes ?? this.drinkReminderMinutes,
      postureReminderRounds:
          postureReminderRounds ?? this.postureReminderRounds,
      drinkReminderEnabled: drinkReminderEnabled ?? this.drinkReminderEnabled,
      postureReminderEnabled:
          postureReminderEnabled ?? this.postureReminderEnabled,
      drinkWindows: drinkWindows ?? this.drinkWindows,
      postureWindows: postureWindows ?? this.postureWindows,
      dndRange: identical(dndRange, _unset)
          ? this.dndRange
          : dndRange as TimeRange?,
      waterLow: waterLow ?? this.waterLow,
      waterHigh: waterHigh ?? this.waterHigh,
      demoMode: demoMode ?? this.demoMode,
      muted: muted ?? this.muted,
      volume: volume ?? this.volume,
    );
  }

  static String? validateDrinkGoal(int value) {
    if (value < 4 || value > 16) return '每天喝水目标需在 4–16 次之间';
    return null;
  }

  static String? validateDrinkReminderMinutes(int value) {
    if (value < 30 || value > 120) return '喝水提醒间隔需在 30–120 分钟之间';
    return null;
  }

  static String? validatePostureReminderRounds(int value) {
    if (value < 1 || value > 4) return '连续含胸轮数需在 1–4 轮之间';
    return null;
  }

  static String? validateWaterThresholds(int low, int high) {
    if (low < 0 || high > 2000) return '水质阈值需在 0–2000 ppm 之间';
    if (low >= high) return '水质上限必须大于下限';
    return null;
  }

  static String? validateWindows(List<TimeRange> windows) {
    if (windows.length > 5) return '生效时段最多 5 段';
    for (final window in windows) {
      if (!window.isValid) return '时段开始时间必须早于结束时间，且不支持跨零点';
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'designMode': designMode.name,
    'onboardingCompleted': onboardingCompleted,
    'drinkGoal': drinkGoal,
    'drinkReminderMinutes': drinkReminderMinutes,
    'postureReminderRounds': postureReminderRounds,
    'drinkReminderEnabled': drinkReminderEnabled,
    'postureReminderEnabled': postureReminderEnabled,
    'drinkWindows': drinkWindows.map((range) => range.toJson()).toList(),
    'postureWindows': postureWindows.map((range) => range.toJson()).toList(),
    'dndRange': dndRange?.toJson(),
    'waterLow': waterLow,
    'waterHigh': waterHigh,
    'demoMode': demoMode,
    'muted': muted,
    'volume': volume,
  };

  /// 服务端 app API 使用 snake_case；`onboardingCompleted` 只属于本地安装。
  Map<String, dynamic> toApiJson() => {
    'design_mode': designMode.name,
    'drink_goal': drinkGoal,
    'drink_reminder_minutes': drinkReminderMinutes,
    'posture_reminder_rounds': postureReminderRounds,
    'drink_reminder_enabled': drinkReminderEnabled,
    'posture_reminder_enabled': postureReminderEnabled,
    'drink_windows': drinkWindows.map((range) => range.toJson()).toList(),
    'posture_windows': postureWindows.map((range) => range.toJson()).toList(),
    'dnd_range': dndRange?.toJson(),
    'water_low': waterLow,
    'water_high': waterHigh,
    'demo_mode': demoMode,
    'muted': muted,
    'volume': volume,
  };

  factory AppSettings.fromApiJson(
    Map<String, dynamic> json, {
    AppSettings? fallback,
  }) {
    final defaults = fallback ?? const AppSettings();
    final dnd = json['dnd_range'];
    return AppSettings(
      designMode: AppDesignMode.fromName(json['design_mode'] as String?),
      onboardingCompleted: defaults.onboardingCompleted,
      drinkGoal: (json['drink_goal'] as num?)?.toInt() ?? defaults.drinkGoal,
      drinkReminderMinutes:
          (json['drink_reminder_minutes'] as num?)?.toInt() ??
          defaults.drinkReminderMinutes,
      postureReminderRounds:
          (json['posture_reminder_rounds'] as num?)?.toInt() ??
          defaults.postureReminderRounds,
      drinkReminderEnabled:
          json['drink_reminder_enabled'] as bool? ??
          defaults.drinkReminderEnabled,
      postureReminderEnabled:
          json['posture_reminder_enabled'] as bool? ??
          defaults.postureReminderEnabled,
      drinkWindows: _windowsFromJson(json['drink_windows'], defaults.drinkWindows),
      postureWindows: _windowsFromJson(
        json['posture_windows'],
        defaults.postureWindows,
      ),
      dndRange: dnd is Map<String, dynamic> ? TimeRange.fromJson(dnd) : null,
      waterLow: (json['water_low'] as num?)?.toInt() ?? defaults.waterLow,
      waterHigh: (json['water_high'] as num?)?.toInt() ?? defaults.waterHigh,
      demoMode: json['demo_mode'] as bool? ?? defaults.demoMode,
      muted: json['muted'] as bool? ?? defaults.muted,
      volume: (json['volume'] as num?)?.toInt() ?? defaults.volume,
    );
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    const defaults = AppSettings();
    final drinkWindows = _windowsFromJson(
      json['drinkWindows'],
      defaults.drinkWindows,
    );
    final postureWindows = _windowsFromJson(
      json['postureWindows'],
      defaults.postureWindows,
    );
    final dnd = json['dndRange'];
    return AppSettings(
      designMode: AppDesignMode.fromName(json['designMode'] as String?),
      onboardingCompleted:
          json['onboardingCompleted'] as bool? ?? defaults.onboardingCompleted,
      drinkGoal: (json['drinkGoal'] as num?)?.toInt() ?? defaults.drinkGoal,
      drinkReminderMinutes:
          (json['drinkReminderMinutes'] as num?)?.toInt() ??
          defaults.drinkReminderMinutes,
      postureReminderRounds:
          (json['postureReminderRounds'] as num?)?.toInt() ??
          defaults.postureReminderRounds,
      drinkReminderEnabled:
          json['drinkReminderEnabled'] as bool? ??
          defaults.drinkReminderEnabled,
      postureReminderEnabled:
          json['postureReminderEnabled'] as bool? ??
          defaults.postureReminderEnabled,
      drinkWindows: drinkWindows,
      postureWindows: postureWindows,
      dndRange: dnd is Map<String, dynamic> ? TimeRange.fromJson(dnd) : null,
      waterLow: (json['waterLow'] as num?)?.toInt() ?? defaults.waterLow,
      waterHigh: (json['waterHigh'] as num?)?.toInt() ?? defaults.waterHigh,
      demoMode: json['demoMode'] as bool? ?? defaults.demoMode,
      muted: json['muted'] as bool? ?? defaults.muted,
      volume: (json['volume'] as num?)?.toInt() ?? defaults.volume,
    );
  }

  static List<TimeRange> _windowsFromJson(
    Object? raw,
    List<TimeRange> fallback,
  ) {
    if (raw is! List) return fallback;
    final ranges = raw
        .whereType<Map<String, dynamic>>()
        .map(TimeRange.fromJson)
        .where((range) => range.isValid)
        .toList();
    return ranges.isEmpty ? fallback : ranges;
  }
}
