import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../models/async_status.dart';
import '../models/voice.dart';
import '../services/repositories/smart_bottle_repository.dart';
import '../services/storage/local_store.dart';
import '../services/voice/voice_processor.dart';
import '../utils/copywriting.dart';
import 'debug_provider.dart';
import 'dependency_providers.dart';

class VoiceLibraryNotifier extends StateNotifier<VoiceLibrary> {
  VoiceLibraryNotifier(this._store, this._repository, super.initialState);

  final LocalStore _store;
  final SmartBottleRepository _repository;

  Future<void> _persist(VoiceLibrary next) async {
    state = next;
    await _store.saveVoices(next);
  }

  Future<void> applyLibrary(VoiceLibrary library) async {
    await _persist(library);
  }

  Future<void> select(VoiceScene scene, String id) async {
    final next = state.select(scene, id);
    try {
      await _repository.selectVoice(scene, id);
    } catch (_) {
      return;
    }
    await _persist(next);
  }

  Future<void> resetToBuiltin(VoiceScene scene) async {
    final next = state.resetToBuiltin(scene);
    try {
      await _repository.resetVoice(scene);
    } catch (_) {
      return;
    }
    await _persist(next);
  }

  Future<bool> add(VoiceScene scene, VoiceClip clip) async {
    if (!state.canAdd(scene)) return false;
    await _persist(state.add(scene, clip));
    return true;
  }

  Future<void> remove(VoiceScene scene, String id) async {
    try {
      await _repository.removeVoice(scene, id);
    } catch (_) {
      return;
    }
    await _persist(state.remove(scene, id));
  }
}

final voiceLibraryProvider =
    StateNotifierProvider<VoiceLibraryNotifier, VoiceLibrary>((ref) {
      final store = ref.watch(localStoreProvider);
      final repository = ref.watch(repositoryProvider);
      return VoiceLibraryNotifier(store, repository, store.loadVoices());
    });

@immutable
class VoiceEditState {
  const VoiceEditState({
    required this.draft,
    required this.saveState,
    required this.previewing,
  });

  final VoiceDraft draft;
  final VoiceSaveState saveState;
  final bool previewing;

  VoiceEditState copyWith({
    VoiceDraft? draft,
    VoiceSaveState? saveState,
    bool? previewing,
  }) {
    return VoiceEditState(
      draft: draft ?? this.draft,
      saveState: saveState ?? this.saveState,
      previewing: previewing ?? this.previewing,
    );
  }
}

class VoiceDraftNotifier extends StateNotifier<VoiceEditState> {
  VoiceDraftNotifier(this._ref, this._scene, this._processor, this._repository)
    : super(
        VoiceEditState(
          draft: VoiceDraft(
            scene: _scene,
            text: Copywriting.defaultVoiceText,
            durationSeconds: 8.2,
          ),
          saveState: const VoiceSaveIdle(),
          previewing: false,
        ),
      );

  final Ref _ref;
  final VoiceScene _scene;
  final VoiceProcessor _processor;
  final SmartBottleRepository _repository;

  VoiceDraft _draftWith({
    VoiceSource? source,
    String? text,
    String? clipName,
    double? durationSeconds,
    bool? previewed,
    String? selectedBuiltinId,
  }) {
    return state.draft.copyWith(
      source: source,
      text: text,
      clipName: clipName,
      durationSeconds: durationSeconds,
      previewed: previewed ?? false,
      selectedBuiltinId: selectedBuiltinId,
    );
  }

  void setSource(VoiceSource source) {
    state = state.copyWith(
      draft: _draftWith(
        source: source,
        durationSeconds: switch (source) {
          VoiceSource.recording => 8.2,
          VoiceSource.upload => 6.5,
          _ => state.draft.durationSeconds,
        },
      ),
      saveState: const VoiceSaveIdle(),
    );
  }

  void setText(String value) {
    final truncated = _truncate(value);
    state = state.copyWith(
      draft: _draftWith(text: truncated),
      saveState: const VoiceSaveIdle(),
    );
  }

  void useRecordingSample() {
    state = state.copyWith(
      draft: _draftWith(
        source: VoiceSource.recording,
        clipName: '示例录音',
        durationSeconds: 8.2,
      ),
      saveState: const VoiceSaveIdle(),
    );
  }

  void useUploadSample() {
    state = state.copyWith(
      draft: _draftWith(
        source: VoiceSource.upload,
        clipName: '示例音频',
        durationSeconds: 6.5,
      ),
      saveState: const VoiceSaveIdle(),
    );
  }

  Future<void> preview() async {
    if (state.previewing || state.saveState.isBusy) return;
    state = state.copyWith(previewing: true);
    try {
      await _processor.preview(state.draft);
      if (!mounted) return;
      state = state.copyWith(
        previewing: false,
        draft: state.draft.copyWith(previewed: true),
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        previewing: false,
        saveState: const VoiceSaveFailed('试听失败，再试一次'),
      );
    }
  }

  Future<void> chooseBuiltin(String id) async {
    await _ref.read(voiceLibraryProvider.notifier).select(_scene, id);
    final clip = _ref.read(voiceLibraryProvider).currentFor(_scene);
    if (clip == null) return;
    state = state.copyWith(saveState: VoiceSaveSuccess(clip));
  }

  Future<void> save() async {
    if (state.saveState.isBusy) return;
    if (state.draft.source == VoiceSource.builtin) {
      final id = state.draft.selectedBuiltinId;
      if (id == null) {
        state = state.copyWith(saveState: const VoiceSaveFailed('先选一条内置语音'));
        return;
      }
      await chooseBuiltin(id);
      return;
    }
    if (!state.draft.previewed) {
      state = state.copyWith(saveState: const VoiceSaveFailed('先试听，再保存'));
      return;
    }
    final library = _ref.read(voiceLibraryProvider);
    if (!library.canAdd(_scene)) {
      state = state.copyWith(
        saveState: const VoiceSaveFailed('每个场景最多 5 条，先删一条'),
      );
      return;
    }

    state = state.copyWith(saveState: const VoiceSaveChecking());
    try {
      await _processor.review(state.draft);
      if (_ref.read(debugProvider).forceVoiceReviewFailure) {
        state = state.copyWith(
          saveState: const VoiceSaveFailed(Copywriting.voiceReviewFailed),
        );
        return;
      }
      final clip = await _repository.addVoice(state.draft);
      final added = await _ref
          .read(voiceLibraryProvider.notifier)
          .add(_scene, clip);
      if (!mounted) return;
      if (!added) {
        state = state.copyWith(
          saveState: const VoiceSaveFailed('每个场景最多 5 条，先删一条'),
        );
        return;
      }
      state = state.copyWith(saveState: VoiceSaveSuccess(clip));
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        saveState: const VoiceSaveFailed('保存失败，内容已保留，再试一次'),
      );
    }
  }

  String _truncate(String value) {
    if (value.runes.length <= AppConfig.voiceTextMaxLength) return value;
    return String.fromCharCodes(value.runes.take(AppConfig.voiceTextMaxLength));
  }
}

final voiceDraftProvider = StateNotifierProvider.autoDispose
    .family<VoiceDraftNotifier, VoiceEditState, VoiceScene>((ref, scene) {
      final processor = ref.watch(voiceProcessorProvider);
      final repository = ref.watch(repositoryProvider);
      return VoiceDraftNotifier(ref, scene, processor, repository);
    });
