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
  });

  final String id;
  final String name;
  final VoiceSource source;
  final double durationSeconds;
  final String? subtitle;
  final DateTime? createdAt;

  bool get isBuiltin => source == VoiceSource.builtin;

  VoiceClip copyWith({
    String? id,
    String? name,
    VoiceSource? source,
    double? durationSeconds,
    String? subtitle,
    DateTime? createdAt,
  }) {
    return VoiceClip(
      id: id ?? this.id,
      name: name ?? this.name,
      source: source ?? this.source,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      subtitle: subtitle ?? this.subtitle,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source.name,
    'durationSeconds': durationSeconds,
    'subtitle': subtitle,
    'createdAt': createdAt?.toIso8601String(),
  };

  factory VoiceClip.fromJson(Map<String, dynamic> json) {
    return VoiceClip(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '未命名语音',
      source: VoiceSource.fromName(json['source'] as String?),
      durationSeconds: (json['durationSeconds'] as num?)?.toDouble() ?? 8.2,
      subtitle: json['subtitle'] as String?,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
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
    );
  }
}

@immutable
class VoiceLibrary {
  const VoiceLibrary({required this.clips, required this.currentIds});

  final Map<VoiceScene, List<VoiceClip>> clips;
  final Map<VoiceScene, String> currentIds;

  factory VoiceLibrary.defaults() {
    return const VoiceLibrary(
      clips: {
        VoiceScene.drink: [
          VoiceClip(
            id: 'drink_builtin_1',
            name: '毒舌女声',
            source: VoiceSource.builtin,
            durationSeconds: 8.2,
            subtitle: '内置 · 当前',
          ),
          VoiceClip(
            id: 'drink_builtin_2',
            name: '冷淡男声',
            source: VoiceSource.builtin,
            durationSeconds: 7.1,
            subtitle: '内置',
          ),
          VoiceClip(
            id: 'drink_rec_1',
            name: '录音 12-03 14:20',
            source: VoiceSource.recording,
            durationSeconds: 12.0,
            subtitle: '录音',
          ),
          VoiceClip(
            id: 'drink_text_1',
            name: '你昨天让我温柔点',
            source: VoiceSource.text,
            durationSeconds: 9.4,
            subtitle: '文字',
          ),
        ],
        VoiceScene.posture: [
          VoiceClip(
            id: 'posture_builtin_1',
            name: '坐直啦',
            source: VoiceSource.builtin,
            durationSeconds: 6.8,
            subtitle: '内置 · 当前',
          ),
          VoiceClip(
            id: 'posture_builtin_2',
            name: '别跟屏幕道歉',
            source: VoiceSource.builtin,
            durationSeconds: 7.6,
            subtitle: '内置',
          ),
        ],
      },
      currentIds: {
        VoiceScene.drink: 'drink_builtin_1',
        VoiceScene.posture: 'posture_builtin_1',
      },
    );
  }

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
    this.previewed = false,
    this.selectedBuiltinId,
  });

  final VoiceScene scene;
  final VoiceSource source;
  final String text;
  final String clipName;
  final double durationSeconds;
  final bool previewed;
  final String? selectedBuiltinId;

  VoiceDraft copyWith({
    VoiceScene? scene,
    VoiceSource? source,
    String? text,
    String? clipName,
    double? durationSeconds,
    bool? previewed,
    String? selectedBuiltinId,
  }) {
    return VoiceDraft(
      scene: scene ?? this.scene,
      source: source ?? this.source,
      text: text ?? this.text,
      clipName: clipName ?? this.clipName,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      previewed: previewed ?? this.previewed,
      selectedBuiltinId: selectedBuiltinId ?? this.selectedBuiltinId,
    );
  }
}
