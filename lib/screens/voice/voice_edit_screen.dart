import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/async_status.dart';
import '../../models/voice.dart';
import '../../providers/settings_provider.dart';
import '../../providers/voice_providers.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/voice_source_selector.dart';

class VoiceEditScreen extends ConsumerStatefulWidget {
  const VoiceEditScreen({super.key, required this.scene});

  final VoiceScene scene;

  @override
  ConsumerState<VoiceEditScreen> createState() => _VoiceEditScreenState();
}

class _VoiceEditScreenState extends ConsumerState<VoiceEditScreen> {
  late final TextEditingController _textController;

  @override
  void initState() {
    super.initState();
    final draft = ref.read(voiceDraftProvider(widget.scene)).draft;
    _textController = TextEditingController(text: draft.text);
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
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
                fontWeight: FontWeight.w600,
                color: tokens.accent,
              ),
            ),
          ),
        ),
      ),
      children: [
        VoiceSourceSelector(
          selected: draft.source,
          onChanged: (source) => ref.read(provider.notifier).setSource(source),
        ),
        const SizedBox(height: 14),
        if (draft.source == VoiceSource.builtin)
          _BuiltinPicker(
            clips: library
                .clipsFor(widget.scene)
                .where((clip) => clip.isBuiltin)
                .toList(),
            onChoose: (id) => ref.read(provider.notifier).chooseBuiltin(id),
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
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.scene == VoiceScene.drink
                    ? '连续 ${settings.drinkReminderMinutes} 分钟没喝水时播放，每日最多 8 次。'
                    : '连续 ${settings.postureReminderRounds} 轮含胸时播放，每日最多 10 次。',
                style: TextStyle(fontSize: 13, height: 1.6, color: tokens.fg),
              ),
              const SizedBox(height: 4),
              Text(
                '静音或不在生效时段内只记录不播放；内置语音会预置进设备作兜底音。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CupertinoTextField(
            controller: controller,
            maxLines: 4,
            maxLength: 60,
            onChanged: onChanged,
            style: TextStyle(fontSize: 16, height: 1.5, color: tokens.fg),
            placeholder: '写一句提醒，最多 60 字…',
            placeholderStyle: TextStyle(color: tokens.sub, fontSize: 15),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(),
          ),
          const SizedBox(height: 8),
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
  const _BuiltinPicker({required this.clips, required this.onChoose});

  final List<VoiceClip> clips;
  final ValueChanged<String> onChoose;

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
                trailing: Text(
                  '选用',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: tokens.accent,
                  ),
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
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.badBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: TextStyle(fontSize: 12, height: 1.5, color: tokens.bad),
      ),
    );
  }
}
