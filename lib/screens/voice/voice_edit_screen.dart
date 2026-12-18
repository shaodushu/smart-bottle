import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/async_status.dart';
import '../../models/voice.dart';
import '../../providers/dependency_providers.dart';
import '../../providers/settings_provider.dart';
import '../../providers/voice_providers.dart';
import '../../services/voice/voice_player.dart';
import '../../services/voice/voice_recorder.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/sketch/blueprint.dart';
import '../../widgets/sketch/sketch_box.dart';
import '../../widgets/voice_recording_studio.dart';
import '../../widgets/voice_source_selector.dart';

class VoiceEditScreen extends ConsumerStatefulWidget {
  const VoiceEditScreen({super.key, required this.scene});

  final VoiceScene scene;

  @override
  ConsumerState<VoiceEditScreen> createState() => _VoiceEditScreenState();
}

class _VoiceEditScreenState extends ConsumerState<VoiceEditScreen> {
  late final TextEditingController _textController;
  final VoiceRecorder _recorder = VoiceRecorder();
  final VoicePlayer _player = VoicePlayer();
  Timer? _ticker;
  StreamSubscription<void>? _previewSub;
  bool _isRecording = false;
  bool _previewing = false;
  int _elapsedSeconds = 0;

  @override
  void initState() {
    super.initState();
    final draft = ref.read(voiceDraftProvider(widget.scene)).draft;
    _textController = TextEditingController(text: draft.text);
    _previewSub = _player.onComplete.listen((_) {
      if (mounted) setState(() => _previewing = false);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _previewSub?.cancel();
    _recorder.dispose();
    _player.dispose();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _startRecord() async {
    final started = await _recorder.start();
    if (!mounted) return;
    if (!started) {
      showAppToast(context, '拿不到麦克风权限，请在系统设置里允许录音');
      return;
    }
    setState(() {
      _isRecording = true;
      _previewing = false;
      _elapsedSeconds = 0;
    });
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsedSeconds++);
    });
  }

  Future<void> _stopRecord() async {
    _ticker?.cancel();
    final bytes = await _recorder.stop();
    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _previewing = false;
    });
    if (bytes == null || bytes.isEmpty) {
      showAppToast(context, '录音失败，再试一次');
      return;
    }
    final seconds = _elapsedSeconds <= 0
        ? (bytes.length / 32000).clamp(0.3, 120.0).toDouble()
        : _elapsedSeconds.toDouble();
    ref
        .read(voiceDraftProvider(widget.scene).notifier)
        .setRecordedAudio(bytes, seconds);
    showAppToast(
      context,
      '录音完成（${seconds.toStringAsFixed(1)} 秒），可以试听',
      tone: AppToastTone.success,
    );
  }

  Future<void> _cancelRecord() async {
    _ticker?.cancel();
    if (_isRecording) {
      try {
        await _recorder.stop(); // 丢弃这段录音
      } catch (_) {
        // ignore
      }
    }
    if (!mounted) return;
    setState(() {
      _isRecording = false;
      _previewing = false;
      _elapsedSeconds = 0;
    });
    ref
        .read(voiceDraftProvider(widget.scene).notifier)
        .setRecordedAudio(Uint8List(0), 0);
    showAppToast(context, '已取消录音');
  }

  void _onSourceChanged(VoiceSource source) {
    if (_isRecording) {
      _cancelRecord();
    }
    if (_previewing) {
      _player.stop();
      setState(() => _previewing = false);
    }
    ref.read(voiceDraftProvider(widget.scene).notifier).setSource(source);
  }

  Future<void> _reRecord() async {
    await _player.stop();
    if (!mounted) return;
    setState(() {
      _previewing = false;
      _elapsedSeconds = 0;
    });
    ref
        .read(voiceDraftProvider(widget.scene).notifier)
        .setRecordedAudio(Uint8List(0), 0);
    await _startRecord();
  }

  Future<void> _previewRecorded() async {
    if (_previewing) {
      await _player.stop();
      if (mounted) setState(() => _previewing = false);
      return;
    }
    final bytes = ref.read(voiceDraftProvider(widget.scene)).draft.audioBytes;
    if (bytes == null || bytes.isEmpty) return;
    await _player.playBytes(bytes);
    if (mounted) setState(() => _previewing = true);
  }

  Future<void> _previewClip(String clipId) async {
    final repository = ref.read(repositoryProvider);
    final bytes = await repository.voiceAudio(clipId);
    if (!mounted) return;
    if (bytes == null) {
      showAppToast(context, '这条语音还没有音频文件');
      return;
    }
    await _player.playBytes(bytes);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final provider = voiceDraftProvider(widget.scene);
    final state = ref.watch(provider);
    final draft = state.draft;
    final settings = ref.watch(settingsProvider);
    final library = ref.watch(voiceLibraryProvider);

    ref.listen(provider, (previous, next) {
      if (next.saveState is VoiceSaveSuccess) {
        showAppToast(context, '已保存并设为当前语音');
        if (context.canPop()) context.pop();
      }
    });

    final isBusy = state.saveState.isBusy;

    return AppPageScaffold(
      title: '新建语音',
      trailing: Semantics(
        button: true,
        enabled: !isBusy,
        label: '保存语音',
        child: GestureDetector(
          onTap: isBusy ? null : _save,
          behavior: HitTestBehavior.opaque,
          child: Opacity(
            opacity: isBusy ? 0.4 : 1,
            child: Text(
              '保存',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w500,
                color: tokens.accent,
              ),
            ),
          ),
        ),
      ),
      children: [
        VoiceSourceSelector(
          selected: draft.source,
          onChanged: _onSourceChanged,
        ),
        const SizedBox(height: 10),
        const TechDivider(),
        const SizedBox(height: 2),
        if (draft.source == VoiceSource.builtin)
          _BuiltinPicker(
            clips: library
                .clipsFor(widget.scene)
                .where((clip) => clip.isBuiltin)
                .toList(),
            onChoose: (id) => ref.read(provider.notifier).chooseBuiltin(id),
            onPreview: _previewClip,
          )
        else if (draft.source == VoiceSource.recording)
          VoiceRecordingStudio(
            isRecording: _isRecording,
            elapsedSeconds: _elapsedSeconds,
            hasClip: draft.hasRecording,
            clipSeconds: draft.durationSeconds,
            isPreviewing: _previewing,
            onStart: _startRecord,
            onCancel: _cancelRecord,
            onConfirm: _stopRecord,
            onPreview: _previewRecorded,
            onReRecord: _reRecord,
          )
        else
          _TextEditor(
            controller: _textController,
            count: draft.text.runes.length,
            onChanged: (value) => ref.read(provider.notifier).setText(value),
          ),
        if (state.saveState is VoiceSaveFailed) ...[
          const SizedBox(height: 12),
          _ErrorBanner(message: (state.saveState as VoiceSaveFailed).message),
        ],
        const AppSectionLabel('这句话什么时候响'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.scene == VoiceScene.drink
                    ? '连续 ${settings.drinkReminderMinutes} 分钟没喝水时播放，每日最多 8 次。'
                    : '连续 ${settings.postureReminderRounds} 轮不够直时播放，每日最多 10 次。',
                style: TextStyle(fontSize: 13, height: 1.6, color: tokens.fg),
              ),
              const SizedBox(height: 2),
              Text(
                '静音或不在生效时段内只记录不播放；内置语音会预置进设备作兜底音。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '任一环节失败都不会清空你已输入的内容。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Future<void> _save() async {
    await ref.read(voiceDraftProvider(widget.scene).notifier).save();
  }
}

class _TextEditor extends StatelessWidget {
  const _TextEditor({
    required this.controller,
    required this.count,
    required this.onChanged,
  });

  final TextEditingController controller;
  final int count;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 92),
            child: CupertinoTextField(
              controller: controller,
              maxLines: 5,
              maxLength: 60,
              onChanged: onChanged,
              style: TextStyle(fontSize: 16, height: 1.55, color: tokens.fg),
              placeholder: '写一句提醒，最多 60 字…',
              placeholderStyle: TextStyle(color: tokens.sub, fontSize: 15),
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: const BoxDecoration(),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(
                '$count / 60 字',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BuiltinPicker extends StatelessWidget {
  const _BuiltinPicker({
    required this.clips,
    required this.onChoose,
    required this.onPreview,
  });

  final List<VoiceClip> clips;
  final ValueChanged<String> onChoose;
  final ValueChanged<String> onPreview;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '内置语音会预置进设备作兜底音，不能删。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        AppList(
          children: [
            for (var i = 0; i < clips.length; i++)
              AppListRow(
                title: clips[i].name,
                subtitle: clips[i].source.label,
                isLast: i == clips.length - 1,
                onTap: () => onChoose(clips[i].id),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (clips[i].hasAudio)
                      GestureDetector(
                        onTap: () => onPreview(clips[i].id),
                        behavior: HitTestBehavior.opaque,
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: AppIcon(
                            AppIcons.playCircle,
                            size: 22,
                            color: tokens.accentText,
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Text(
                      '选用',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: tokens.accentText,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SketchBox(
      fill: tokens.badBg,
      stroke: tokens.bad.withValues(alpha: 0.45),
      strokeWidth: 1.2,
      radius: 12,
      seed: 6,
      shadow: false,
      doubleStroke: false,
      padding: const EdgeInsets.all(12),
      child: Text(
        message,
        style: TextStyle(fontSize: 12, height: 1.5, color: tokens.badInk),
      ),
    );
  }
}
