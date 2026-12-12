import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/posture.dart';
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
import '../../theme/app_motion.dart';
import '../../theme/app_tokens.dart';
import '../../utils/copywriting.dart';
import '../../utils/date_formats.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_list.dart';
import '../../widgets/mascot_view.dart';
import '../../widgets/press_scale.dart';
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
          greeting: '${user.greeting(now)}，${user.name}',
          dateLabel: '${formatMonthDay(now)} ${formatWeekday(now)}',
          onDevice: () => context.push(RoutePaths.device),
          onSettings: () => context.push(RoutePaths.settings),
        ),
        if (tokens.isMinimal) ...[
          const SizedBox(height: 28),
        ] else ...[
          const SizedBox(height: 12),
          _Roast(
            text: empty ? Copywriting.firstDayRoast : Copywriting.homeRoast,
            offline: offline,
          ),
          const SizedBox(height: 14),
        ],
        Opacity(
          opacity: offline ? 0.6 : 1,
          child: _DrinkProgressCard(
            count: count,
            goal: goal,
            totalMl: totalMl,
            remainingMl: device.waterRemainingMl,
            capacityMl: device.bottleCapacityMl,
            empty: empty,
          ),
        ),
        const SizedBox(height: 12),
        Opacity(
          opacity: offline ? 0.6 : 1,
          child: tokens.isMinimal
              ? _MinimalInfoRows(
                  latestPosture: latestPosture,
                  currentWater: currentWater,
                  nextReminder: nextReminder,
                  empty: empty,
                  onPosture: () => context.go(RoutePaths.posture),
                  onWater: () => context.push(RoutePaths.water),
                )
              : _VibeInfoCards(
                  latestPosture: latestPosture,
                  recentPostures: posture.day.recent(6).reversed.toList(),
                  currentWater: currentWater,
                  reminderCount: reminderCount,
                  lastAtLabel: reminder.summary.lastAtLabel,
                  lastSceneLabel: reminder.summary.lastSceneLabel,
                  nextReminder: nextReminder,
                  empty: empty,
                  onPosture: () => context.go(RoutePaths.posture),
                  onWater: () => context.push(RoutePaths.water),
                  onRemind: () => context.go(RoutePaths.remind),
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
    return PressScale(
      onTap: onTap,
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
    required this.remainingMl,
    required this.capacityMl,
    required this.empty,
  });

  final int count;
  final int goal;
  final int totalMl;
  final int remainingMl;
  final int capacityMl;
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
                TweenAnimationBuilder<int>(
                  tween: IntTween(begin: 0, end: count),
                  duration: AppMotion.progress,
                  curve: AppMotion.out,
                  builder: (context, animatedCount, _) => Text(
                    '$animatedCount',
                    style: TextStyle(
                      fontSize: 70,
                      height: 0.9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -2,
                      color: tokens.fg,
                    ),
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
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: progress),
              duration: AppMotion.progress,
              curve: AppMotion.out,
              builder: (context, animated, _) => Container(
                height: 2,
                color: tokens.line,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: animated,
                  child: Container(color: tokens.fg),
                ),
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
            const SizedBox(height: 4),
            Text(
              '剩余 $remainingMl ml / 容量 $capacityMl ml',
              style: Theme.of(context).textTheme.bodySmall,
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
                    TweenAnimationBuilder<int>(
                      tween: IntTween(begin: 0, end: totalMl),
                      duration: AppMotion.progress,
                      curve: AppMotion.out,
                      builder: (context, animatedMl, _) => Text(
                        '$animatedMl',
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          height: 1,
                        ),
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
                const SizedBox(height: 4),
                Text(
                  '剩余 $remainingMl ml / 容量 $capacityMl ml',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 极简版：三行纯文本，沿用原型 A1「坐姿 / 水质 / 下次抽查」的文案。
class _MinimalInfoRows extends StatelessWidget {
  const _MinimalInfoRows({
    required this.latestPosture,
    required this.currentWater,
    required this.nextReminder,
    required this.empty,
    required this.onPosture,
    required this.onWater,
  });

  final PostureRecord? latestPosture;
  final WaterReading? currentWater;
  final String nextReminder;
  final bool empty;
  final VoidCallback onPosture;
  final VoidCallback onWater;

  @override
  Widget build(BuildContext context) {
    return AppList(
      children: [
        AppListRow(
          title: '坐姿',
          trailing: _plainValue(
            context,
            latestPosture == null
                ? (empty ? '还没开始' : '今天还没查过')
                : '${latestPosture!.timeLabel}　${latestPosture!.result.label} ${latestPosture!.score}',
          ),
          onTap: onPosture,
        ),
        AppListRow(
          title: '水质',
          trailing: _plainValue(
            context,
            currentWater == null
                ? '未测'
                : '${currentWater!.ppm} ppm　${currentWater!.grade.label}',
          ),
          onTap: onWater,
        ),
        AppListRow(
          title: '下次抽查',
          trailing: _plainValue(context, empty ? '--' : nextReminder),
          onTap: onPosture,
          isLast: true,
        ),
      ],
    );
  }

  Widget _plainValue(BuildContext context, String text) {
    final tokens = context.tokens;
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        color: tokens.sub,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// 互动版：原型 B1 的三张独立卡片——坐姿带迷你柱，水质/提醒带图标与 chip。
class _VibeInfoCards extends StatelessWidget {
  const _VibeInfoCards({
    required this.latestPosture,
    required this.recentPostures,
    required this.currentWater,
    required this.reminderCount,
    required this.lastAtLabel,
    required this.lastSceneLabel,
    required this.nextReminder,
    required this.empty,
    required this.onPosture,
    required this.onWater,
    required this.onRemind,
  });

  final PostureRecord? latestPosture;
  final List<PostureRecord> recentPostures;
  final WaterReading? currentWater;
  final int reminderCount;
  final String lastAtLabel;
  final String lastSceneLabel;
  final String nextReminder;
  final bool empty;
  final VoidCallback onPosture;
  final VoidCallback onWater;
  final VoidCallback onRemind;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      children: [
        PressScale(
          onTap: onPosture,
          child: AppCard(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '最近一次坐姿',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        latestPosture == null
                            ? '-- 分'
                            : '${latestPosture!.score} 分',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        latestPosture == null
                            ? '今天还没查过'
                            : '${latestPosture!.timeLabel} 抽查',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (latestPosture != null)
                      AppChip(
                        label: latestPosture!.result.label,
                        tone: latestPosture!.result == PostureResult.upright
                            ? AppChipTone.good
                            : AppChipTone.bad,
                      ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 34,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final record in recentPostures) ...[
                            Container(
                              width: 8,
                              height: (6 + record.score * 0.26).clamp(
                                8.0,
                                34.0,
                              ),
                              decoration: BoxDecoration(
                                color: record.result == PostureResult.slouch
                                    ? tokens.bad
                                    : tokens.accent.withValues(
                                        alpha: record == recentPostures.last
                                            ? 1
                                            : 0.55,
                                      ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(width: 5),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        PressScale(
          onTap: onWater,
          child: AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: tokens.accentSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: const Text('💧', style: TextStyle(fontSize: 15)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        currentWater == null
                            ? '水质未测'
                            : '水质 ${currentWater!.ppm} ppm',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        currentWater == null
                            ? '把探头放进水里再测'
                            : currentWater!.dateLabel,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (currentWater != null)
                  AppChip(
                    label: currentWater!.grade.label,
                    tone: switch (currentWater!.grade) {
                      WaterGrade.good => AppChipTone.good,
                      WaterGrade.medium => AppChipTone.warn,
                      WaterGrade.bad => AppChipTone.bad,
                    },
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        PressScale(
          onTap: onRemind,
          child: AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: tokens.warnBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: const Text('🔔', style: TextStyle(fontSize: 15)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        empty ? '今天还没提醒' : '今天提醒过 $reminderCount 次',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        empty ? '到点我再说' : '上次 $lastAtLabel · $lastSceneLabel',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                AppChip(label: '下次 $nextReminder', tone: AppChipTone.warn),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
