import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/reminder.dart';
import '../models/voice.dart';
import '../services/mock/mock_seed.dart';
import 'dependency_providers.dart';

@immutable
class ReminderState {
  const ReminderState({required this.summary, required this.scene});

  final ReminderSummary summary;
  final VoiceScene scene;

  ReminderState copyWith({ReminderSummary? summary, VoiceScene? scene}) {
    return ReminderState(
      summary: summary ?? this.summary,
      scene: scene ?? this.scene,
    );
  }
}

class ReminderNotifier extends StateNotifier<ReminderState> {
  ReminderNotifier(ReminderSummary initial)
    : super(ReminderState(summary: initial, scene: VoiceScene.drink));

  void setScene(VoiceScene scene) {
    state = state.copyWith(scene: scene);
  }

  void refresh(ReminderSummary summary) {
    state = state.copyWith(summary: summary);
  }
}

final reminderProvider = StateNotifierProvider<ReminderNotifier, ReminderState>(
  (ref) {
    final clock = ref.watch(clockProvider);
    return ReminderNotifier(MockSeed.reminderSummary(clock.now()));
  },
);
