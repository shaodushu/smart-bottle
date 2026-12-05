import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/time_range.dart';
import '../../models/voice.dart';
import '../../providers/reminder_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/voice_providers.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../utils/copywriting.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_nav_bar.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_segmented.dart';
import '../../widgets/app_switch.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/number_stepper_sheet.dart';
import '../../widgets/time_range_editor_sheet.dart';
import '../../widgets/voice_preview_card.dart';

class ReminderScreen extends ConsumerStatefulWidget {
  const ReminderScreen({super.key});

  @override
  ConsumerState<ReminderScreen> createState() => _ReminderScreenState();
}

class _ReminderScreenState extends ConsumerState<ReminderScreen> {
  bool _playing = false;
  Timer? _playTimer;

  @override
  void dispose() {
    _playTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final settings = ref.watch(settingsProvider);
    final reminder = ref.watch(reminderProvider);
    final library = ref.watch(voiceLibraryProvider);
    final scene = reminder.scene;
    final current = library.currentFor(scene);
    final clips = library.clipsFor(scene);
    final enabled = settings.reminderEnabledFor(scene);
    final windows = settings.windowsFor(scene);
    final isDrink = scene == VoiceScene.drink;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      children: [
        AppNavBar(
          title: '提醒',
          showBack: false,
          actions: [
            GestureDetector(
              onTap: _resetVoice,
              behavior: HitTestBehavior.opaque,
              child: Text(
                '恢复默认',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.sub,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        AppSegmented<VoiceScene>(
          values: VoiceScene.values,
          selected: scene,
          labelBuilder: (value) => value.label,
          onChanged: (value) =>
              ref.read(reminderProvider.notifier).setScene(value),
        ),
        const AppSectionLabel('场景'),
        AppList(
          children: [
            AppListRow(
              title: isDrink ? '喝水提醒' : '坐姿提醒',
              subtitle: '关掉=不再出声，记录照常',
              trailing: AppSwitch(
                value: enabled,
                onChanged: (value) => _apply(
                  ref
                      .read(settingsProvider.notifier)
                      .setReminderEnabled(scene, value),
                ),
              ),
              isLast: true,
            ),
          ],
        ),
        const AppSectionLabel('节奏'),
        AppList(
          children: [
            AppListRow(
              title: isDrink ? '连续没喝' : '连续含胸',
              trailing: _Value(
                text: isDrink
                    ? (settings.demoMode
                          ? '2 分钟（演示）'
                          : '${settings.drinkReminderMinutes} 分钟')
                    : '${settings.postureReminderRounds} 轮',
                showChevron: true,
              ),
              onTap: isDrink ? _editDrinkInterval : _editRounds,
            ),
            AppListRow(
              title: '生效时段',
              trailing: _Value(
                text: windows.isEmpty
                    ? '未设置'
                    : windows.map((range) => range.label).join('、'),
                showChevron: true,
              ),
              onTap: _editWindows,
            ),
            AppListRow(
              title: '免打扰',
              trailing: _Value(
                text: settings.dndRange?.label ?? '未设置',
                showChevron: true,
              ),
              onTap: _editDnd,
            ),
            AppListRow(
              title: '每日上限',
              trailing: _Value(text: '${isDrink ? 8 : 10} 次'),
              isLast: true,
            ),
          ],
        ),
        if (settings.demoMode) ...[
          const SizedBox(height: 8),
          Text(
            '演示模式：抽查 1 分钟、提醒 2 分钟；顶部橙条可退出。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const AppSectionLabel('当前语音'),
        VoicePreviewCard(
          clip: current,
          playing: _playing,
          onPlay: _togglePreview,
        ),
        const AppSectionLabel('语音库'),
        if (clips.isEmpty)
          const _EmptyText(text: '还没有语音，点下面新建一条。')
        else
          AppList(
            children: [
              for (var i = 0; i < clips.length; i++)
                AppListRow(
                  title: clips[i].name,
                  subtitle: clips[i].source.label,
                  isLast: i == clips.length - 1,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (clips[i].id == current?.id)
                        const AppChip(label: '当前', tone: AppChipTone.blue)
                      else
                        GestureDetector(
                          onTap: () => _selectVoice(clips[i].id),
                          behavior: HitTestBehavior.opaque,
                          child: Text(
                            '选用',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: tokens.accent,
                            ),
                          ),
                        ),
                      if (!clips[i].isBuiltin) ...[
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => _deleteVoice(clips[i].id),
                          behavior: HitTestBehavior.opaque,
                          child: Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: tokens.bad,
                          ),
                        ),
                      ],
                    ],
                  ),
                  onTap: () => _selectVoice(clips[i].id),
                ),
            ],
          ),
        const SizedBox(height: 12),
        AppButton(
          label: '新建语音',
          icon: Icons.add,
          variant: AppButtonVariant.soft,
          expand: true,
          onPressed: () =>
              context.push('${RoutePaths.voice}?scene=${scene.name}'),
        ),
        const SizedBox(height: 14),
        Text(
          '${Copywriting.voiceFooter}\n${Copywriting.restoreDefaultHint}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  void _togglePreview() {
    _playTimer?.cancel();
    if (_playing) {
      setState(() => _playing = false);
      return;
    }
    setState(() => _playing = true);
    _playTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _playing = false);
    });
  }

  Future<void> _selectVoice(String id) async {
    final scene = ref.read(reminderProvider).scene;
    await ref.read(voiceLibraryProvider.notifier).select(scene, id);
    if (mounted) showAppToast(context, '已设为当前语音');
  }

  Future<void> _deleteVoice(String id) async {
    final scene = ref.read(reminderProvider).scene;
    await ref.read(voiceLibraryProvider.notifier).remove(scene, id);
    if (mounted) showAppToast(context, '已删除这条语音');
  }

  Future<void> _resetVoice() async {
    final scene = ref.read(reminderProvider).scene;
    await ref.read(voiceLibraryProvider.notifier).resetToBuiltin(scene);
    if (mounted) showAppToast(context, '已切回内置第一条，自制语音保留');
  }

  Future<void> _apply(Future<String?> future) async {
    final message = await future;
    if (message != null && mounted) showAppToast(context, message);
  }

  Future<void> _editDrinkInterval() async {
    final settings = ref.read(settingsProvider);
    final value = await showNumberStepperSheet(
      context,
      title: '多久没喝提醒',
      value: settings.drinkReminderMinutes,
      min: 30,
      max: 120,
      step: 5,
      suffix: ' 分钟',
      caption: '连续这么久没有「喝了」记录时提醒。',
    );
    if (value == null || !mounted) return;
    await _apply(
      ref.read(settingsProvider.notifier).setDrinkReminderMinutes(value),
    );
  }

  Future<void> _editRounds() async {
    final settings = ref.read(settingsProvider);
    final value = await showNumberStepperSheet(
      context,
      title: '连续几轮含胸提醒',
      value: settings.postureReminderRounds,
      min: 1,
      max: 4,
      suffix: ' 轮',
      caption: '出现一轮坐直会清零；无人轮次不增不减。',
    );
    if (value == null || !mounted) return;
    await _apply(
      ref.read(settingsProvider.notifier).setPostureReminderRounds(value),
    );
  }

  Future<void> _editWindows() async {
    final scene = ref.read(reminderProvider).scene;
    final windows = ref.read(settingsProvider).windowsFor(scene);
    final result = await showTimeRangeEditorSheet(
      context,
      title: scene == VoiceScene.drink ? '喝水生效时段' : '坐姿生效时段',
      ranges: windows,
    );
    if (result == null || !mounted) return;
    await _apply(ref.read(settingsProvider.notifier).setWindows(scene, result));
  }

  Future<void> _editDnd() async {
    final dnd = ref.read(settingsProvider).dndRange;
    final result = await showTimeRangeEditorSheet(
      context,
      title: '免打扰时段',
      ranges: dnd == null ? const <TimeRange>[] : [dnd],
      single: true,
    );
    if (result == null || !mounted) return;
    await _apply(
      ref
          .read(settingsProvider.notifier)
          .setDndRange(result.isEmpty ? null : result.first),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value({required this.text, this.showChevron = false});

  final String text;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: tokens.sub,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (showChevron) ...[
          const SizedBox(width: 2),
          Icon(Icons.chevron_right, size: 17, color: tokens.sub),
        ],
      ],
    );
  }
}

class _EmptyText extends StatelessWidget {
  const _EmptyText({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(text, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}
