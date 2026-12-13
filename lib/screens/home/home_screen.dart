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
import '../../widgets/sparkline.dart';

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
    final unbound = !device.paired;
    final empty =
        unbound ||
        debug.emptyToday ||
        (today.isEmpty && posture.day.checks == 0 && water.readings.isEmpty);
    final offline = debug.forceOffline || !device.online;
    final goal = settings.drinkGoal;
    final count = empty ? 0 : today.drankCount;
    final totalMl = empty ? 0 : today.totalMl;
    final lastDrank = empty ? null : today.lastDrankEvent;
    final latestPosture = empty || posture.day.records.isEmpty
        ? null
        : posture.day.recent(1).first;
    final currentWater = empty ? null : water.current;
    final postureChecks = empty ? 0 : posture.day.checks;
    final postureAvg = empty ? 0 : posture.day.avgScore;
    final postureUpright = empty ? 0 : posture.day.uprightCount;
    final postureSlouch = empty ? 0 : posture.day.slouchCount;
    final reminderCount = empty ? 0 : reminder.summary.todayCount;
    final nextReminder = empty
        ? '--'
        : (settings.demoMode ? '2 分钟' : reminder.summary.nextAtLabel);
    final roastText = empty
        ? Copywriting.firstDayRoast
        : _homeRoastText(
            waterKnown: currentWater != null,
            waterGood: currentWater?.grade == WaterGrade.good,
            drinkDone: goal > 0 && count >= goal,
            postureKnown: postureChecks > 0,
            postureGood: postureChecks > 0 && postureSlouch == 0,
            count: count,
          );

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
          const SizedBox(height: 6),
          _Roast(
            text: roastText,
            offline: offline,
            onDrink: () => context.go(RoutePaths.drink),
            onPosture: () => context.go(RoutePaths.posture),
          ),
          const SizedBox(height: 10),
        ],
        Opacity(
          opacity: offline ? 0.6 : 1,
          child: _DrinkProgressCard(
            count: count,
            goal: goal,
            totalMl: totalMl,
            remainingMl: device.waterRemainingMl,
            capacityMl: device.bottleCapacityMl,
            lastDrankLabel: lastDrank?.timeLabel,
            empty: empty,
            onTap: tokens.isMinimal
                ? null
                : () => context.go(RoutePaths.drink),
          ),
        ),
        SizedBox(height: tokens.isMinimal ? 12 : 10),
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
                  currentWater: currentWater,
                  waterHistory: water.readings,
                  postureChecks: postureChecks,
                  postureAvg: postureAvg,
                  postureUpright: postureUpright,
                  postureSlouch: postureSlouch,
                  recentPostures: posture.day.recent(7).reversed.toList(),
                  onPosture: () => context.go(RoutePaths.posture),
                  onWater: () => context.push(RoutePaths.water),
                ),
        ),
        SizedBox(height: tokens.isMinimal ? 16 : 12),
        AppButton(
          label: unbound
              ? '还没有绑定设备'
              : (offline ? '设备离线，测不了' : '测一次水质'),
          onPressed: (unbound || offline)
              ? null
              : () => context.push('${RoutePaths.water}?autostart=1'),
          expand: true,
        ),
        if (!tokens.isMinimal) ...[
          const SizedBox(height: 9),
          PressScale(
            onTap: () => context.go(RoutePaths.remind),
            child: Text(
              '${empty ? '今天还没提醒' : '今天提醒过 $reminderCount 次'} · '
              '下次 $nextReminder',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: tokens.sub),
            ),
          ),
          const SizedBox(height: 4),
        ],
        if (tokens.isMinimal) const SizedBox(height: 14),
        Text(
          unbound
              ? '还没有绑定设备 · 去「设备」页添加'
              : '${device.name} ${offline ? '离线' : '在线'} · '
                    '音量 ${settings.muted ? '静音' : settings.volume} · '
                    '${device.lastHeartbeatLabel}同步',
          textAlign: TextAlign.center,
          style: tokens.isMinimal
              ? Theme.of(context).textTheme.bodySmall
              : TextStyle(fontSize: 10.5, color: tokens.sub),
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
  const _Roast({
    required this.text,
    required this.offline,
    required this.onDrink,
    required this.onPosture,
  });

  final String text;
  final bool offline;
  final VoidCallback onDrink;
  final VoidCallback onPosture;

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
        MascotView(size: 56, gray: offline),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: tokens.card.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  text,
                  style: TextStyle(fontSize: 12, height: 1.55, color: tokens.fg),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _QuickReply(
                    label: '这就去喝',
                    primary: true,
                    onTap: onDrink,
                  ),
                  const SizedBox(width: 8),
                  _QuickReply(
                    label: '坐直一点',
                    primary: false,
                    onTap: onPosture,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _QuickReply extends StatelessWidget {
  const _QuickReply({
    required this.label,
    required this.primary,
    required this.onTap,
  });

  final String label;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return PressScale(
      onTap: onTap,
      child: Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? tokens.accent : tokens.grayBg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: primary ? FontWeight.w700 : FontWeight.w400,
            color: primary ? tokens.accentInk : tokens.sub,
            height: 1,
          ),
        ),
      ),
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
    required this.lastDrankLabel,
    required this.empty,
    this.onTap,
  });

  final int count;
  final int goal;
  final int totalMl;
  final int remainingMl;
  final int capacityMl;
  final String? lastDrankLabel;
  final bool empty;
  final VoidCallback? onTap;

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
    final percent = (progress * 100).round();
    final done = goal > 0 && count >= goal;
    final chipTone = empty
        ? AppChipTone.gray
        : (done ? AppChipTone.good : AppChipTone.warn);
    final commentBg = empty
        ? tokens.grayBg
        : (done ? tokens.goodBg : tokens.warnBg);
    final commentFg = empty
        ? tokens.sub
        : (done ? tokens.good : tokens.warn);
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        children: [
          Row(
            children: [
              Text('今日喝水', style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              AppChip(
                label: empty ? '还没开始' : '完成 $percent%',
                tone: chipTone,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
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
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              height: 1,
                              color: tokens.fg,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 1),
                          child: Text(
                            ' / $goal 次',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: tokens.sub,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      empty
                          ? '还没记录'
                          : '$totalMl ml'
                                '${lastDrankLabel == null ? '' : ' · 最近 $lastDrankLabel'}',
                      style: TextStyle(fontSize: 11, color: tokens.sub),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              StatRing(
                value: count,
                target: goal,
                size: 44,
                showLabel: false,
                strokeWidth: 6,
              ),
            ],
          ),
          const SizedBox(height: 8),
          _Commentary(
            text: _drinkComment(count: count, goal: goal, empty: empty),
            background: commentBg,
            foreground: commentFg,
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
    required this.currentWater,
    required this.waterHistory,
    required this.postureChecks,
    required this.postureAvg,
    required this.postureUpright,
    required this.postureSlouch,
    required this.recentPostures,
    required this.onPosture,
    required this.onWater,
  });

  final WaterReading? currentWater;
  final List<WaterReading> waterHistory;
  final int postureChecks;
  final int postureAvg;
  final int postureUpright;
  final int postureSlouch;
  final List<PostureRecord> recentPostures;
  final VoidCallback onPosture;
  final VoidCallback onWater;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _WaterCard(
          currentWater: currentWater,
          history: waterHistory,
          onTap: onWater,
        ),
        const SizedBox(height: 10),
        _PostureCard(
          checks: postureChecks,
          avgScore: postureAvg,
          uprightCount: postureUpright,
          slouchCount: postureSlouch,
          recent: recentPostures,
          onTap: onPosture,
        ),
      ],
    );
  }
}

class _WaterCard extends StatelessWidget {
  const _WaterCard({
    required this.currentWater,
    required this.history,
    required this.onTap,
  });

  final WaterReading? currentWater;
  final List<WaterReading> history;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final water = currentWater;
    final grade = water?.grade;
    final chipTone = switch (grade) {
      WaterGrade.good => AppChipTone.good,
      WaterGrade.medium => AppChipTone.warn,
      WaterGrade.bad => AppChipTone.bad,
      null => AppChipTone.gray,
    };
    final commentBg = switch (grade) {
      WaterGrade.good => tokens.accentSoft,
      WaterGrade.medium => tokens.warnBg,
      WaterGrade.bad => tokens.badBg,
      null => tokens.grayBg,
    };
    final commentFg = switch (grade) {
      WaterGrade.good => tokens.accent,
      WaterGrade.medium => tokens.warn,
      WaterGrade.bad => tokens.bad,
      null => tokens.sub,
    };
    final values = history.reversed
        .take(5)
        .map((reading) => reading.ppm.toDouble())
        .toList();
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        children: [
          Row(
            children: [
              Text('最近水质', style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              if (water != null)
                AppChip(label: grade!.label, tone: chipTone),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          water == null ? '未测' : '${water.ppm}',
                          style: TextStyle(
                            fontSize: water == null ? 18 : 22,
                            fontWeight: FontWeight.w800,
                            height: 1,
                            color: tokens.fg,
                          ),
                        ),
                        if (water != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 1),
                            child: Text(
                              ' ppm',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: tokens.sub,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      water?.dateLabel ?? '把探头放进水里再测',
                      style: TextStyle(fontSize: 11, color: tokens.sub),
                    ),
                  ],
                ),
              ),
              if (values.isNotEmpty) ...[
                const SizedBox(width: 12),
                SizedBox(
                  width: 64,
                  height: 44,
                  child: Sparkline(values: values, height: 44),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          _Commentary(
            text: _waterComment(grade),
            background: commentBg,
            foreground: commentFg,
          ),
        ],
      ),
    );
  }
}

class _PostureCard extends StatelessWidget {
  const _PostureCard({
    required this.checks,
    required this.avgScore,
    required this.uprightCount,
    required this.slouchCount,
    required this.recent,
    required this.onTap,
  });

  final int checks;
  final int avgScore;
  final int uprightCount;
  final int slouchCount;
  final List<PostureRecord> recent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final hasData = checks > 0;
    final commentBg = !hasData
        ? tokens.grayBg
        : (slouchCount > 0 ? tokens.warnBg : tokens.goodBg);
    final commentFg = !hasData
        ? tokens.sub
        : (slouchCount > 0 ? tokens.warn : tokens.good);
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        children: [
          Row(
            children: [
              Text('今日坐姿', style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              AppChip(
                label: hasData ? '含胸 $slouchCount 次' : '今天还没查',
                tone: !hasData
                    ? AppChipTone.gray
                    : (slouchCount > 0
                          ? AppChipTone.warn
                          : AppChipTone.good),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '平均 ',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: tokens.sub,
                          ),
                        ),
                        Text(
                          hasData ? '$avgScore' : '--',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            height: 1,
                            color: tokens.fg,
                          ),
                        ),
                        Text(
                          ' 分',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: tokens.sub,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      hasData
                          ? '抽查 $checks 次 · 坐直 $uprightCount 次'
                          : '今天还没抽查',
                      style: TextStyle(fontSize: 11, color: tokens.sub),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _PostureBars(records: recent),
            ],
          ),
          const SizedBox(height: 8),
          _Commentary(
            text: _postureComment(checks: checks, slouchCount: slouchCount),
            background: commentBg,
            foreground: commentFg,
          ),
        ],
      ),
    );
  }
}

class _PostureBars extends StatelessWidget {
  const _PostureBars({required this.records});

  final List<PostureRecord> records;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bars = records.take(7).toList();
    return SizedBox(
      height: 44,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 7; i++) ...[
            Container(
              width: 8,
              height: i < bars.length
                  ? (10 + bars[i].score * 0.32).clamp(10.0, 42.0).toDouble()
                  : 10,
              decoration: BoxDecoration(
                color: i < bars.length
                    ? (bars[i].result == PostureResult.slouch
                          ? tokens.orange
                          : tokens.accent)
                    : tokens.line,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            if (i < 6) const SizedBox(width: 5),
          ],
        ],
      ),
    );
  }
}

class _Commentary extends StatelessWidget {
  const _Commentary({
    required this.text,
    required this.background,
    required this.foreground,
  });

  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const MascotView(size: 18),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 11, height: 1.5, color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}

String _homeRoastText({
  required bool waterKnown,
  required bool waterGood,
  required bool drinkDone,
  required bool postureKnown,
  required bool postureGood,
  required int count,
}) {
  if (waterKnown && waterGood && (!drinkDone || !postureGood)) {
    return '水质给我长脸，你和你的坐姿给我丢人。';
  }
  if (waterKnown && !waterGood) {
    return '水质都这样了，你还敢喝？先换杯水。';
  }
  if (drinkDone && postureGood) {
    return '今天喝水到位，坐姿也像个人了。保持。';
  }
  if (!drinkDone && postureGood) {
    return '坐姿还行，水才喝 $count 次，你是想靠光合作用？';
  }
  if (drinkDone && postureKnown && !postureGood) {
    return '水喝够了，坐姿还得练。别让杯子看你笑话。';
  }
  if (!postureKnown) {
    return '今天还没抽查坐姿，先坐直了让我看看。';
  }
  return Copywriting.homeRoast;
}

String _drinkComment({
  required int count,
  required int goal,
  required bool empty,
}) {
  if (empty || count == 0) return '今天还没喝，杯子都快认出你了。';
  if (goal <= 0) return '已经喝了 $count 次，继续保持。';
  if (count >= goal) return '目标达成。今天这杯水，算你有点良心。';
  final progress = count / goal;
  if (progress >= 0.75) return '已经 $count 次，快到目标了，别停在最后几口。';
  if (progress >= 0.5) return '才喝 $count 次，刚过半，你是仙人掌吗？';
  return '才喝 $count 次，离目标还差 ${goal - count} 次，别装忙。';
}

String _waterComment(WaterGrade? grade) {
  return switch (grade) {
    WaterGrade.good => '这水干净得很，放心喝，别拿水质当借口。',
    WaterGrade.medium => '水质一般，先凑合喝，别拿它当借口。',
    WaterGrade.bad => '水质偏高，先别急着喝，换杯水再说。',
    null => '还没测过。把探头放进水里，点下面这个按钮。',
  };
}

String _postureComment({required int checks, required int slouchCount}) {
  if (checks == 0) return '今天还没抽查，坐直点让我看看。';
  if (slouchCount > 0) return '又含胸了。现在坐直，未来才不驼背哦。';
  return '坐得挺直，继续保持，别三分钟热度。';
}

