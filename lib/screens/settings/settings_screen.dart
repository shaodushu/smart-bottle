import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/voice.dart';
import '../../providers/auth_provider.dart';
import '../../providers/device_provider.dart';
import '../../providers/settings_provider.dart';
import '../../router/route_paths.dart';
import '../../screens/auth/auth_common.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/status_banner.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final device = ref.watch(deviceProvider);
    final auth = ref.watch(authProvider);
    final reminderOn =
        settings.reminderEnabledFor(VoiceScene.drink) ||
        settings.reminderEnabledFor(VoiceScene.posture);

    final offlineBanner = ref.watch(statusBannerVisibleProvider);
    return AppPageScaffold(
      wavyDivider: !offlineBanner,
      title: '我的',
      showBack: false,
      children: [
        const AppSectionLabel(
          '账号',
          padding: EdgeInsets.only(top: 0, bottom: 7),
        ),
        AppList(
          children: [
            AppListRow(
              title: auth.isLoggedIn
                  ? (auth.user?.displayName.isNotEmpty == true
                        ? auth.user!.displayName
                        : (auth.user?.email ?? '未登录'))
                  : '未登录',
              subtitle: auth.isLoggedIn
                  ? (auth.user?.email ?? '')
                  : '登录后同步设备与记录',
              showChevron: true,
              onTap: () {
                if (auth.isLoggedIn) {
                  context.push(RoutePaths.profile);
                } else {
                  openLogin(context, next: RoutePaths.settings);
                }
              },
              isLast: true,
            ),
          ],
        ),
        const AppSectionLabel('提醒'),
        AppList(
          children: [
            AppListRow(
              title: '提醒设置',
              subtitle:
                  '喝水 ${settings.drinkReminderMinutes} 分钟 · 坐姿 ${settings.postureReminderRounds} 轮',
              trailing: _Value(
                text: reminderOn ? '已开启' : '已关闭',
                showChevron: true,
              ),
              onTap: () => _openGated(context, ref, RoutePaths.reminders),
              isLast: true,
            ),
          ],
        ),
        const AppSectionLabel('目标'),
        AppList(
          children: [
            AppListRow(
              title: '喝水目标',
              subtitle: '每天 ${settings.drinkGoal} 次',
              showChevron: true,
              onTap: () => _openGated(context, ref, RoutePaths.goal),
              isLast: true,
            ),
          ],
        ),
        const AppSectionLabel('数据'),
        AppList(
          children: [
            AppListRow(
              title: '水质与保留',
              subtitle:
                  '阈值 ${settings.waterLow}/${settings.waterHigh} ppm · 本地保留 30 天',
              showChevron: true,
              onTap: () => _openGated(context, ref, RoutePaths.dataSettings),
              isLast: true,
            ),
          ],
        ),
        const AppSectionLabel('设备'),
        AppList(
          children: [
            AppListRow(
              title: '我的设备',
              subtitle: device.paired
                  ? [
                      device.name,
                      if (device.modelLabel.isNotEmpty) device.modelLabel,
                      if (device.firmwareLabel.isNotEmpty)
                        '固件 ${device.firmwareLabel}',
                    ].join(' · ')
                  : '还没有绑定设备',
              trailing: _Value(
                text: device.paired ? (device.online ? '在线' : '离线') : '',
                showChevron: true,
              ),
              onTap: () => _openGated(context, ref, RoutePaths.device),
              isLast: true,
            ),
          ],
        ),
        const AppSectionLabel('关于'),
        AppList(
          children: [
            AppListRow(
              title: '喝一杯水 · 桌面健康助手',
              subtitle: 'v0.5.2',
              isLast: true,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          '提醒和目标改完即生效；数据阈值在数据页点保存。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  void _openGated(BuildContext context, WidgetRef ref, String path) {
    requireLoginOr(
      context,
      loggedIn: ref.read(authProvider).isLoggedIn,
      next: path,
      onLoggedIn: () => context.push(path),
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
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        if (showChevron) ...[
          const SizedBox(width: 2),
          AppIcon(AppIcons.chevronRight, size: 17, color: tokens.sub),
        ],
      ],
    );
  }
}
