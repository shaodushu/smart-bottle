import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

@immutable
class DebugOverrides {
  const DebugOverrides({
    this.emptyToday = false,
    this.forceOffline = false,
    this.forceMeasureTimeout = false,
    this.forceMeasureInvalid = false,
    this.forcePairingFailure = false,
    this.forceVoiceReviewFailure = false,
    this.failSettingsWrite = false,
  });

  final bool emptyToday;
  final bool forceOffline;
  final bool forceMeasureTimeout;
  final bool forceMeasureInvalid;
  final bool forcePairingFailure;
  final bool forceVoiceReviewFailure;
  final bool failSettingsWrite;

  bool get hasAnyOverride =>
      emptyToday ||
      forceOffline ||
      forceMeasureTimeout ||
      forceMeasureInvalid ||
      forcePairingFailure ||
      forceVoiceReviewFailure ||
      failSettingsWrite;

  DebugOverrides copyWith({
    bool? emptyToday,
    bool? forceOffline,
    bool? forceMeasureTimeout,
    bool? forceMeasureInvalid,
    bool? forcePairingFailure,
    bool? forceVoiceReviewFailure,
    bool? failSettingsWrite,
  }) {
    return DebugOverrides(
      emptyToday: emptyToday ?? this.emptyToday,
      forceOffline: forceOffline ?? this.forceOffline,
      forceMeasureTimeout: forceMeasureTimeout ?? this.forceMeasureTimeout,
      forceMeasureInvalid: forceMeasureInvalid ?? this.forceMeasureInvalid,
      forcePairingFailure: forcePairingFailure ?? this.forcePairingFailure,
      forceVoiceReviewFailure:
          forceVoiceReviewFailure ?? this.forceVoiceReviewFailure,
      failSettingsWrite: failSettingsWrite ?? this.failSettingsWrite,
    );
  }
}

class DebugOverridesNotifier extends StateNotifier<DebugOverrides> {
  DebugOverridesNotifier() : super(const DebugOverrides());

  void setEmptyToday(bool value) {
    state = state.copyWith(emptyToday: value);
  }

  void setForceOffline(bool value) {
    state = state.copyWith(forceOffline: value);
  }

  void setMeasureFailure({required bool timeout, required bool invalid}) {
    state = state.copyWith(
      forceMeasureTimeout: timeout,
      forceMeasureInvalid: invalid,
    );
  }

  void setForcePairingFailure(bool value) {
    state = state.copyWith(forcePairingFailure: value);
  }

  void setForceVoiceReviewFailure(bool value) {
    state = state.copyWith(forceVoiceReviewFailure: value);
  }

  void setFailSettingsWrite(bool value) {
    state = state.copyWith(failSettingsWrite: value);
  }

  void reset() {
    state = const DebugOverrides();
  }
}

final debugProvider =
    StateNotifierProvider<DebugOverridesNotifier, DebugOverrides>((ref) {
      return DebugOverridesNotifier();
    });
