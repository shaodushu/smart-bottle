import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../config/app_config.dart';

enum VoiceScene {
  drink,
  posture;

  String get label => this == VoiceScene.drink ? '喝水' : '坐姿';

  static VoiceScene fromName(String? name) {
    return VoiceScene.values.firstWhere(
      (scene) => scene.name == name,
      orElse: () => VoiceScene.drink,
    );
  }
}

enum VoiceSource {
  builtin,
  text,
  recording,
  upload;

  String get label {
    switch (this) {
      case VoiceSource.builtin:
        return '内置';
      case VoiceSource.text:
        return '文字';
      case VoiceSource.recording:
        return '录音';
      case VoiceSource.upload:
        return '上传';
    }
  }

  static VoiceSource fromName(String? name) {
    return VoiceSource.values.firstWhere(
      (source) => source.name == name,
      orElse: () => VoiceSource.builtin,
    );
  }
}

@immutable
class VoiceClip {
  const VoiceClip({
    required this.id,
    required this.name,
    required this.source,
    required this.durationSeconds,
    this.subtitle,
    this.createdAt,
    this.hasAudio = false,
  });

  final String id;
  final String name;
  final VoiceSource source;
  final double durationSeconds;
  final String? subtitle;
  final DateTime? createdAt;

  /// 后端是否真的存了音频文件（内置预设与录音都有）。
  final bool hasAudio;

  bool get isBuiltin => source == VoiceSource.builtin;

  VoiceClip copyWith({
    String? id,
    String? name,
    VoiceSource? source,
    double? durationSeconds,
    String? subtitle,
    DateTime? createdAt,
    bool? hasAudio,
  }) {
    return VoiceClip(
      id: id ?? this.id,
      name: name ?? this.name,
      source: source ?? this.source,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      subtitle: subtitle ?? this.subtitle,
      createdAt: createdAt ?? this.createdAt,
      hasAudio: hasAudio ?? this.hasAudio,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source.name,
    'durationSeconds': durationSeconds,
    'subtitle': subtitle,
    'createdAt': createdAt?.toIso8601String(),
    'hasAudio': hasAudio,
  };

  factory VoiceClip.fromJson(Map<String, dynamic> json) {
    return VoiceClip(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '未命名语音',
      source: VoiceSource.fromName(json['source'] as String?),
      durationSeconds: (json['durationSeconds'] as num?)?.toDouble() ?? 8.2,
      subtitle: json['subtitle'] as String?,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      hasAudio: json['hasAudio'] as bool? ?? false,
    );
  }

  factory VoiceClip.fromApiJson(Map<String, dynamic> json) {
    return VoiceClip(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '未命名语音',
      source: VoiceSource.fromName(json['source'] as String?),
      durationSeconds: (json['duration_seconds'] as num?)?.toDouble() ?? 8.2,
      subtitle: json['subtitle'] as String?,
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      hasAudio: json['has_audio'] as bool? ?? false,
    );
  }
}

@immutable
class VoiceLibrary {
  const VoiceLibrary({required this.clips, required this.currentIds});

  final Map<VoiceScene, List<VoiceClip>> clips;
  final Map<VoiceScene, String> currentIds;

  static const empty = VoiceLibrary(clips: {}, currentIds: {});

  List<VoiceClip> clipsFor(VoiceScene scene) =>
      List.unmodifiable(clips[scene] ?? const []);

  VoiceClip? currentFor(VoiceScene scene) {
    final list = clips[scene] ?? const <VoiceClip>[];
    if (list.isEmpty) return null;
    final id = currentIds[scene];
    return list.firstWhere(
      (clip) => clip.id == id,
      orElse: () =>
          list.firstWhere((clip) => clip.isBuiltin, orElse: () => list.first),
    );
  }

  bool canAdd(VoiceScene scene) =>
      (clips[scene]?.length ?? 0) < AppConfig.voiceMaxPerScene;

  VoiceLibrary select(VoiceScene scene, String id) {
    final list = clips[scene] ?? const <VoiceClip>[];
    if (!list.any((clip) => clip.id == id)) return this;
    return copyWith(currentIds: {...currentIds, scene: id});
  }

  VoiceLibrary resetToBuiltin(VoiceScene scene) {
    final list = clips[scene] ?? const <VoiceClip>[];
    final builtin = list.where((clip) => clip.isBuiltin).toList();
    if (builtin.isEmpty) return this;
    return copyWith(currentIds: {...currentIds, scene: builtin.first.id});
  }

  VoiceLibrary add(VoiceScene scene, VoiceClip clip) {
    if (!canAdd(scene)) return this;
    final list = [...?clips[scene], clip];
    return VoiceLibrary(
      clips: {...clips, scene: list},
      currentIds: {...currentIds, scene: clip.id},
    );
  }

  VoiceLibrary remove(VoiceScene scene, String id) {
    final list = [...?clips[scene]].where((clip) => clip.id != id).toList();
    String? nextCurrent = currentIds[scene];
    if (nextCurrent == id) {
      final builtins = list.where((clip) => clip.isBuiltin).toList();
      if (builtins.isNotEmpty) {
        nextCurrent = builtins.first.id;
      } else if (list.isNotEmpty) {
        nextCurrent = list.first.id;
      } else {
        nextCurrent = null;
      }
    }
    final nextIds = {...currentIds};
    if (nextCurrent != null) nextIds[scene] = nextCurrent;
    return VoiceLibrary(clips: {...clips, scene: list}, currentIds: nextIds);
  }

  /// 按 clipId 改显示名（找不到则原样返回）。
  VoiceLibrary renameClip(String clipId, String name) {
    var changed = false;
    final next = <VoiceScene, List<VoiceClip>>{};
    for (final entry in clips.entries) {
      final list = <VoiceClip>[];
      for (final clip in entry.value) {
        if (clip.id == clipId) {
          changed = true;
          list.add(clip.copyWith(name: name));
        } else {
          list.add(clip);
        }
      }
      next[entry.key] = list;
    }
    if (!changed) return this;
    return copyWith(clips: next);
  }

  VoiceLibrary copyWith({
    Map<VoiceScene, List<VoiceClip>>? clips,
    Map<VoiceScene, String>? currentIds,
  }) {
    return VoiceLibrary(
      clips: clips ?? this.clips,
      currentIds: currentIds ?? this.currentIds,
    );
  }

  Map<String, dynamic> toJson() => {
    'clips': {
      for (final entry in clips.entries)
        entry.key.name: entry.value.map((clip) => clip.toJson()).toList(),
    },
    'currentIds': {
      for (final entry in currentIds.entries) entry.key.name: entry.value,
    },
  };

  factory VoiceLibrary.fromJson(Map<String, dynamic> json) {
    final rawClips = json['clips'] as Map<String, dynamic>? ?? const {};
    final rawCurrent = json['currentIds'] as Map<String, dynamic>? ?? const {};
    final clips = <VoiceScene, List<VoiceClip>>{};
    for (final scene in VoiceScene.values) {
      final list = rawClips[scene.name] as List<dynamic>?;
      if (list == null) continue;
      clips[scene] = list
          .whereType<Map<String, dynamic>>()
          .map(VoiceClip.fromJson)
          .toList();
    }
    final currentIds = <VoiceScene, String>{};
    for (final scene in VoiceScene.values) {
      final id = rawCurrent[scene.name] as String?;
      if (id != null) currentIds[scene] = id;
    }
    return VoiceLibrary(clips: clips, currentIds: currentIds);
  }

  factory VoiceLibrary.fromApiJson(Map<String, dynamic> json) {
    final rawClips = json['clips'] as Map<String, dynamic>? ?? const {};
    final rawCurrent = json['current_ids'] as Map<String, dynamic>? ?? const {};
    final clips = <VoiceScene, List<VoiceClip>>{};
    for (final scene in VoiceScene.values) {
      final list = rawClips[scene.name] as List<dynamic>?;
      clips[scene] = (list ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(VoiceClip.fromApiJson)
          .toList();
    }
    final currentIds = <VoiceScene, String>{};
    for (final scene in VoiceScene.values) {
      final id = rawCurrent[scene.name] as String?;
      if (id != null) currentIds[scene] = id;
    }
    return VoiceLibrary(clips: clips, currentIds: currentIds);
  }
}

@immutable
class VoiceDraft {
  const VoiceDraft({
    required this.scene,
    this.source = VoiceSource.text,
    this.text = '',
    this.clipName = '',
    this.durationSeconds = 8.2,
    this.selectedBuiltinId,
    this.audioBytes,
  });

  final VoiceScene scene;
  final VoiceSource source;
  final String text;
  final String clipName;
  final double durationSeconds;
  final String? selectedBuiltinId;

  /// 刚录好的 WAV（保存时上传到后端）。
  final Uint8List? audioBytes;

  bool get hasRecording => audioBytes != null && audioBytes!.isNotEmpty;

  VoiceDraft copyWith({
    VoiceScene? scene,
    VoiceSource? source,
    String? text,
    String? clipName,
    double? durationSeconds,
    String? selectedBuiltinId,
    Uint8List? audioBytes,
  }) {
    return VoiceDraft(
      scene: scene ?? this.scene,
      source: source ?? this.source,
      text: text ?? this.text,
      clipName: clipName ?? this.clipName,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      selectedBuiltinId: selectedBuiltinId ?? this.selectedBuiltinId,
      audioBytes: audioBytes ?? this.audioBytes,
    );
  }
}
