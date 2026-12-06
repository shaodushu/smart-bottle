import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/water.dart';
import '../../providers/debug_provider.dart';
import '../../providers/dependency_providers.dart';
import '../../providers/device_provider.dart';
import '../../providers/drink_provider.dart';
import '../../providers/posture_provider.dart';
import '../../providers/reminder_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/user_provider.dart';
import '../../providers/water_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../utils/copywriting.dart';
import '../../utils/date_formats.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_list.dart';
import '../../widgets/mascot_view.dart';
import '../../widgets/ring_progress.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final settings = ref.watch(settingsProvider);
    final device = ref.watch(deviceProvider);
    final drink = ref.watch(drinkProvider);
    final posture = ref.watch(postureProvider);
    final water = ref.watch(waterProvider);
    final reminder = ref.watch(reminderProvider);
    final user = ref.watch(userProvider);
    final debug = ref.watch(debugProvider);
    final now = ref.watch(clockProvider).now();

    final today = drink.days.last;
    final empty =
        debug.emptyToday ||
        (today.isEmpty && posture.day.checks == 0 && water.readings.isEmpty);
    final offline = debug.forceOffline || !device.online;
    final goal = settings.drinkGoal;
    final count = empty ? 0 : today.drankCount;
    final totalMl = empty ? 0 : today.totalMl;
    final latestPosture = empty || posture.day.records.isEmpty
        ? null
        : posture.day.recent(1).first;
    final currentWater = empty ? null : water.current;
    final reminderCount = empty ? 0 : reminder.summary.todayCount;
    final nextReminder = empty
        ? '--'
        : (settings.demoMode ? '2 分钟' : reminder.summary.nextAtLabel);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      children: [
        _HomeHeader(
          greeting:
              '${user.greeting(now)}，${user.name}',
          dateLabel: '${formatMonthDay(now)} ${formatWeekday(now)}',
          onDevice: () => context.push(RoutePaths.device),
          onSettings: () => context.push(RoutePaths.settings),
        ),
        const SizedBox(height: 12),
        _Roast(
          text: empty ? Copywriting.firstDayRoast : Copywriting.homeRoast,
          offline: offline,
        ),
        const SizedBox(height: 14),
        Opacity(
          opacity: offline ? 0.6 : 1,
          child: _DrinkProgressCard(
            count: count,
            goal: goal,
            totalMl: totalMl,
            empty: empty,
          ),
        ),
        const SizedBox(height: 12),
        Opacity(
          opacity: offline ? 0.6 : 1,
          child: AppList(
            children: [
              AppListRow(
                title: '坐姿 · 最近抽查',
                trailing: _RowValue(
                  text: latestPosture == null
                      ? (empty ? '还没开始' : '今天还没查过')
                      : '${latestPosture.score} 分',
                ),
                onTap: () => context.go(RoutePaths.posture),
              ),
              AppListRow(
                title: '水质 · 最近读数',
                trailing: _RowValue(
                  text: currentWater == null ? '未测' : '${currentWater.ppm} ppm',
                  chip: currentWater == null
                      ? null
                      : AppChip(
                          label: currentWater.grade.label,
                          tone: switch (currentWater.grade) {
                            WaterGrade.good => AppChipTone.good,
                            WaterGrade.medium => AppChipTone.warn,
                            WaterGrade.bad => AppChipTone.bad,
                          },
                        ),
                ),
                onTap: () => context.push(RoutePaths.water),
              ),
              AppListRow(
                title: '今天提醒',
                trailing: _RowValue(
                  text: empty ? '还没提醒' : '$reminderCount 次 · 下次 $nextReminder',
                ),
                onTap: () => context.go(RoutePaths.remind),
                isLast: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppButton(
          label: offline ? '设备离线，测不了' : '测一次水质',
          onPressed: offline
              ? null
              : () => context.push('${RoutePaths.water}?autostart=1'),
          expand: true,
        ),
        const SizedBox(height: 14),
        Text(
          '${device.name} ${offline ? '离线' : '在线'} · '
          '音量 ${settings.muted ? '静音' : settings.volume} · '
          '${device.lastHeartbeatLabel}同步',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (tokens.isMinimal) ...[const SizedBox(height: 18), const Divider()],
      ],
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.greeting,
    required this.dateLabel,
    required this.onDevice,
    required this.onSettings,
  });

  final String greeting;
  final String dateLabel;
  final VoidCallback onDevice;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    if (tokens.isMinimal) {
      return Row(
        children: [
          Text(dateLabel, style: Theme.of(context).textTheme.titleMedium),
          const Spacer(),
          GestureDetector(
            onTap: onDevice,
            behavior: HitTestBehavior.opaque,
            child: Text(
              '设备',
              style: TextStyle(
                fontSize: 12.5,
                color: tokens.sub,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(' · ', style: TextStyle(fontSize: 12.5, color: tokens.sub)),
          GestureDetector(
            onTap: onSettings,
            behavior: HitTestBehavior.opaque,
            child: Text(
              '设置 ›',
              style: TextStyle(
                fontSize: 12.5,
                color: tokens.sub,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );
    }

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(greeting, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 3),
              Text(dateLabel, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        _HeaderIcon(icon: Icons.devices_other_outlined, onTap: onDevice),
        const SizedBox(width: 6),
        _HeaderIcon(icon: Icons.settings_outlined, onTap: onSettings),
      ],
    );
  }
}

class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(icon, size: 21, color: tokens.fg),
      ),
    );
  }
}

class _Roast extends StatelessWidget {
  const _Roast({required this.text, required this.offline});

  final String text;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    if (!tokens.showMascot) {
      return Container(
        padding: const EdgeInsets.only(left: 10),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: tokens.fg, width: 2)),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            height: 1.6,
            color: offline ? tokens.sub : tokens.fg,
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MascotView(size: 62, gray: offline),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: tokens.card,
              borderRadius: BorderRadius.circular(16),
              boxShadow: tokens.cardShadow,
            ),
            child: Text(
              text,
              style: TextStyle(fontSize: 13, height: 1.6, color: tokens.fg),
            ),
          ),
        ),
      ],
    );
  }
}

class _DrinkProgressCard extends StatelessWidget {
  const _DrinkProgressCard({
    required this.count,
    required this.goal,
    required this.totalMl,
    required this.empty,
  });

  final int count;
  final int goal;
  final int totalMl;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    if (tokens.isMinimal) {
      final progress = goal <= 0 ? 0.0 : (count / goal).clamp(0.0, 1.0);
      return AppCard(
        flat: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 70,
                    height: 0.9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -2,
                    color: tokens.fg,
                  ),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '/ $goal 次',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: tokens.fg,
                    ),
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '$totalMl ml',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: tokens.fg,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              height: 2,
              color: tokens.line,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: progress,
                child: Container(color: tokens.fg),
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Text(
                  empty ? '还没开始' : '完成 ${(progress * 100).round()}%',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Spacer(),
                Text(
                  '目标 $goal 次',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ),
      );
    }

    final progress = goal <= 0 ? 0.0 : (count / goal).clamp(0.0, 1.0);
    return AppCard(
      child: Row(
        children: [
          StatRing(value: count, target: goal, size: 84),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('今天喝水', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$totalMl',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        height: 1,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text('ml', style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
                const SizedBox(height: 8),
                AppChip(
                  label: empty ? '还没开始' : '完成 ${(progress * 100).round()}%',
                  tone: AppChipTone.blue,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RowValue extends StatelessWidget {
  const _RowValue({required this.text, this.chip});

  final String text;
  final Widget? chip;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (chip != null) ...[chip!, const SizedBox(width: 6)],
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            color: tokens.sub,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 2),
        Icon(Icons.chevron_right, size: 17, color: tokens.sub),
      ],
    );
  }
}
