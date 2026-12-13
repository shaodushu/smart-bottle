import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/api_config.dart';
import '../../models/time_range.dart';
import '../../models/voice.dart';
import '../../providers/auth_provider.dart';
import '../../providers/device_provider.dart';
import '../../providers/settings_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_design_mode.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_segmented.dart';
import '../../widgets/app_stepper.dart';
import '../../widgets/app_switch.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/threshold_editor_sheet.dart';
import '../../widgets/time_range_editor_sheet.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final device = ref.watch(deviceProvider);
    final auth = ref.watch(authProvider);

    return PageScaffold(
      title: '设置',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          const AppSectionLabel('账号', padding: EdgeInsets.only(bottom: 8)),
          AppList(
            children: [
              AppListRow(
                title: auth.user?.displayName.isNotEmpty == true
                    ? auth.user!.displayName
                    : (auth.user?.email ?? '演示账号'),
                subtitle: auth.user?.email ?? '本地演示数据',
                trailing: _Value(
                  text: ApiConfig.useMock ? '演示' : '已登录',
                  showChevron: true,
                ),
                onTap: () => context.push(RoutePaths.profile),
              ),
              AppListRow(
                title: '个人资料与修改密码',
                showChevron: true,
                onTap: () => context.push(RoutePaths.profile),
                isLast: true,
              ),
            ],
          ),
          const AppSectionLabel('外观', padding: EdgeInsets.only(bottom: 8)),
          AppSegmented<AppDesignMode>(
            values: AppDesignMode.values,
            selected: settings.designMode,
            labelBuilder: (mode) => mode.label,
            onChanged: (mode) => _apply(
              context,
              ref.read(settingsProvider.notifier).setDesignMode(mode),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '改完立刻生效：不跳页、数据不变。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const AppSectionLabel('目标与提醒'),
          AppList(
            children: [
              AppListRow(
                title: '每天喝几次',
                trailing: AppStepper(
                  value: settings.drinkGoal,
                  min: 4,
                  max: 16,
                  suffix: ' 次',
                  onChanged: (value) => _apply(
                    context,
                    ref.read(settingsProvider.notifier).setDrinkGoal(value),
                  ),
                ),
              ),
              AppListRow(
                title: '多久没喝提醒',
                trailing: AppStepper(
                  value: settings.drinkReminderMinutes,
                  min: 30,
                  max: 120,
                  step: 5,
                  suffix: ' 分',
                  onChanged: (value) => _apply(
                    context,
                    ref
                        .read(settingsProvider.notifier)
                        .setDrinkReminderMinutes(value),
                  ),
                ),
              ),
              AppListRow(
                title: '连续几轮含胸提醒',
                trailing: AppStepper(
                  value: settings.postureReminderRounds,
                  min: 1,
                  max: 4,
                  suffix: ' 轮',
                  onChanged: (value) => _apply(
                    context,
                    ref
                        .read(settingsProvider.notifier)
                        .setPostureReminderRounds(value),
                  ),
                ),
              ),
              AppListRow(
                title: '喝水提醒',
                subtitle: '关掉只停止出声，记录照常',
                trailing: AppSwitch(
                  value: settings.drinkReminderEnabled,
                  onChanged: (value) => _apply(
                    context,
                    ref
                        .read(settingsProvider.notifier)
                        .setReminderEnabled(VoiceScene.drink, value),
                  ),
                ),
              ),
              AppListRow(
                title: '坐姿提醒',
                subtitle: '关掉只停止出声，记录照常',
                trailing: AppSwitch(
                  value: settings.postureReminderEnabled,
                  onChanged: (value) => _apply(
                    context,
                    ref
                        .read(settingsProvider.notifier)
                        .setReminderEnabled(VoiceScene.posture, value),
                  ),
                ),
              ),
              AppListRow(
                title: '喝水生效时段',
                trailing: _Value(
                  text: _windowsLabel(settings.drinkWindows),
                  showChevron: true,
                ),
                onTap: () => _editWindows(
                  context,
                  ref,
                  VoiceScene.drink,
                  settings.drinkWindows,
                ),
              ),
              AppListRow(
                title: '坐姿生效时段',
                trailing: _Value(
                  text: _windowsLabel(settings.postureWindows),
                  showChevron: true,
                ),
                onTap: () => _editWindows(
                  context,
                  ref,
                  VoiceScene.posture,
                  settings.postureWindows,
                ),
              ),
              AppListRow(
                title: '免打扰',
                trailing: _Value(
                  text: settings.dndRange?.label ?? '未设置',
                  showChevron: true,
                ),
                onTap: () => _editDnd(context, ref, settings.dndRange),
                isLast: true,
              ),
            ],
          ),
          const AppSectionLabel('数据'),
          AppList(
            children: [
              AppListRow(
                title: '水质分级阈值',
                trailing: _Value(
                  text: '${settings.waterLow} / ${settings.waterHigh} ppm',
                  showChevron: true,
                ),
                onTap: () => _editThresholds(
                  context,
                  ref,
                  settings.waterLow,
                  settings.waterHigh,
                ),
              ),
              AppListRow(
                title: '本地保留',
                trailing: _Value(text: '30 天（固定）'),
                isLast: true,
              ),
            ],
          ),
          const AppSectionLabel('设备'),
          AppList(
            children: [
              AppListRow(
                title: '我的设备',
                subtitle: device.paired ? device.name : '还没有绑定设备',
                showChevron: true,
                onTap: () => context.push(RoutePaths.device),
                isLast: true,
              ),
            ],
          ),
          const AppSectionLabel('演示与调试'),
          AppList(
            children: [
              AppListRow(
                title: '演示模式',
                subtitle: '抽查 1 分钟 / 提醒 2 分钟',
                trailing: AppSwitch(
                  value: settings.demoMode,
                  onChanged: (value) => _apply(
                    context,
                    ref.read(settingsProvider.notifier).setDemoMode(value),
                  ),
                ),
              ),
              AppListRow(
                title: '状态预览',
                subtitle: 'S1–S7 与失败路径',
                showChevron: true,
                onTap: () => context.push(RoutePaths.debugStates),
                isLast: true,
              ),
            ],
          ),
          const AppSectionLabel('关于'),
          AppList(
            children: [
              AppListRow(
                title: '喝一杯水 · 桌面健康助手',
                subtitle:
                    'v0.1.0 · ${ApiConfig.useMock ? 'Mock 数据版' : 'API 联调版'}',
                isLast: true,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            '改完即生效、没有保存按钮；改目标当天按新值算、历史不回溯。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  String _windowsLabel(List<TimeRange> windows) {
    if (windows.isEmpty) return '未设置';
    return windows.map((range) => range.label).join('、');
  }

  Future<void> _apply(BuildContext context, Future<String?> future) async {
    final message = await future;
    if (message != null && context.mounted) {
      showAppToast(context, message);
    }
  }

  Future<void> _editWindows(
    BuildContext context,
    WidgetRef ref,
    VoiceScene scene,
    List<TimeRange> windows,
  ) async {
    final result = await showTimeRangeEditorSheet(
      context,
      title: scene == VoiceScene.drink ? '喝水生效时段' : '坐姿生效时段',
      ranges: windows,
    );
    if (result == null || !context.mounted) return;
    await _apply(
      context,
      ref.read(settingsProvider.notifier).setWindows(scene, result),
    );
  }

  Future<void> _editDnd(
    BuildContext context,
    WidgetRef ref,
    TimeRange? current,
  ) async {
    final result = await showTimeRangeEditorSheet(
      context,
      title: '免打扰时段',
      ranges: current == null ? const <TimeRange>[] : [current],
      single: true,
    );
    if (result == null || !context.mounted) return;
    await _apply(
      context,
      ref
          .read(settingsProvider.notifier)
          .setDndRange(result.isEmpty ? null : result.first),
    );
  }

  Future<void> _editThresholds(
    BuildContext context,
    WidgetRef ref,
    int low,
    int high,
  ) async {
    final result = await showThresholdEditorSheet(
      context,
      low: low,
      high: high,
    );
    if (result == null || !context.mounted) return;
    await _apply(
      context,
      ref
          .read(settingsProvider.notifier)
          .setWaterThresholds(result.$1, result.$2),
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
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 190),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: tokens.sub,
              fontWeight: FontWeight.w600,
            ),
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
