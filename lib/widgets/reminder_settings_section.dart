import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/time_range.dart';
import '../models/voice.dart';
import '../providers/reminder_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/voice_providers.dart';
import '../router/route_paths.dart';
import '../theme/app_tokens.dart';
import '../utils/copywriting.dart';
import '../widgets/app_button.dart';
import '../widgets/app_chip.dart';
import '../widgets/app_list.dart';
import '../widgets/app_section_label.dart';
import '../widgets/app_segmented.dart';
import '../widgets/app_switch.dart';
import '../widgets/app_toast.dart';
import '../widgets/number_stepper_sheet.dart';
import '../widgets/time_range_editor_sheet.dart';
import '../widgets/voice_preview_card.dart';

/// 提醒设置二级页的主体：场景切换、开关、节奏、当前语音与语音库。
class ReminderSettingsSection extends ConsumerStatefulWidget {
  const ReminderSettingsSection({super.key});

  @override
  ConsumerState<ReminderSettingsSection> createState() =>
      _ReminderSettingsSectionState();
}

class _ReminderSettingsSectionState
    extends ConsumerState<ReminderSettingsSection> {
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSegmented<VoiceScene>(
          values: VoiceScene.values,
          selected: scene,
          labelBuilder: (value) => value.label,
          onChanged: (value) =>
              ref.read(reminderProvider.notifier).setScene(value),
        ),
        const AppSectionLabel('开关'),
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
              title: isDrink ? '连续没喝' : '连续不够直',
              trailing: _Value(
                text: isDrink
                    ? '${settings.drinkReminderMinutes} 分钟'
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
              subtitle: '当天提醒次数达到后不再提醒，可随时调整',
              trailing: _Value(
                text: '${settings.dailyCapFor(scene)} 次',
                showChevron: true,
              ),
              onTap: _editDailyCap,
              isLast: true,
            ),
          ],
        ),
        const AppSectionLabel('当前语音'),
        VoicePreviewCard(clip: current),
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
                        Icon(
                          CupertinoIcons.circle,
                          size: 20,
                          color: tokens.line,
                        ),
                      if (!clips[i].isBuiltin) ...[
                        const SizedBox(width: 2),
                        GestureDetector(
                          onTap: () => _renameVoice(clips[i]),
                          behavior: HitTestBehavior.opaque,
                          child: Semantics(
                            button: true,
                            label: '修改名称',
                            child: SizedBox(
                              width: 36,
                              height: 44,
                              child: Icon(
                                CupertinoIcons.pencil,
                                size: 17,
                                color: tokens.sub,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        GestureDetector(
                          onTap: () => _deleteVoice(clips[i].id),
                          behavior: HitTestBehavior.opaque,
                          child: Semantics(
                            button: true,
                            label: '删除语音',
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Icon(
                                CupertinoIcons.trash,
                                size: 18,
                                color: tokens.bad,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  onTap: () => _selectVoice(clips[i].id),
                ),
            ],
          ),
        const SizedBox(height: 8),
        AppList(
          children: [
            AppListRow(
              title: '恢复默认语音',
              subtitle: '切回内置第一条，自制语音保留',
              showChevron: true,
              onTap: _resetVoice,
              isLast: true,
            ),
          ],
        ),
        const SizedBox(height: 12),
        AppButton(
          label: '新建语音',
          icon: CupertinoIcons.add,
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

  Future<void> _selectVoice(String id) async {
    final scene = ref.read(reminderProvider).scene;
    await ref.read(voiceLibraryProvider.notifier).select(scene, id);
    if (mounted) showAppToast(context, '已设为当前语音', tone: AppToastTone.success);
  }

  Future<void> _renameVoice(VoiceClip clip) async {
    final controller = TextEditingController(text: clip.name);
    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (dialogContext) {
        return CupertinoAlertDialog(
          title: const Text('修改名称'),
          content: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: CupertinoTextField(
              controller: controller,
              autofocus: true,
              maxLength: 20,
              placeholder: '给这条语音起个名字',
              textInputAction: TextInputAction.done,
              onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text),
              child: const Text('确定'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (result == null || !mounted) return;
    final name = result.trim();
    if (name.isEmpty) {
      showAppToast(context, '名称不能为空', tone: AppToastTone.error);
      return;
    }
    if (name == clip.name) return;
    final ok = await ref
        .read(voiceLibraryProvider.notifier)
        .rename(clip.id, name);
    if (!mounted) return;
    showAppToast(
      context,
      ok ? '已修改名称' : '改名失败，稍后再试',
      tone: ok ? AppToastTone.success : AppToastTone.error,
    );
  }

  Future<void> _deleteVoice(String id) async {
    final scene = ref.read(reminderProvider).scene;
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('删除这条语音？'),
        content: const Text('删除后无法恢复；当前提醒会改用下一条语音。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(voiceLibraryProvider.notifier).remove(scene, id);
    if (mounted) showAppToast(context, '已删除这条语音', tone: AppToastTone.success);
  }

  Future<void> _resetVoice() async {
    final scene = ref.read(reminderProvider).scene;
    await ref.read(voiceLibraryProvider.notifier).resetToBuiltin(scene);
    if (mounted) {
      showAppToast(context, '已切回内置第一条，自制语音保留', tone: AppToastTone.success);
    }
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
      title: '连续几轮不够直提醒',
      value: settings.postureReminderRounds,
      min: 1,
      max: 4,
      suffix: ' 轮',
      caption: '出现一轮坐姿良好会清零；无人轮次不增不减。',
    );
    if (value == null || !mounted) return;
    await _apply(
      ref.read(settingsProvider.notifier).setPostureReminderRounds(value),
    );
  }

  Future<void> _editDailyCap() async {
    final scene = ref.read(reminderProvider).scene;
    final settings = ref.read(settingsProvider);
    final value = await showNumberStepperSheet(
      context,
      title: '每日提醒上限',
      value: settings.dailyCapFor(scene),
      min: 1,
      max: 24,
      step: 1,
      suffix: ' 次',
      caption: '当天该场景提醒到这个次数后不再提醒；测试阶段可随时调整。',
    );
    if (value == null || !mounted) return;
    await _apply(ref.read(settingsProvider.notifier).setDailyCap(scene, value));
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
          Icon(CupertinoIcons.chevron_forward, size: 17, color: tokens.sub),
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
