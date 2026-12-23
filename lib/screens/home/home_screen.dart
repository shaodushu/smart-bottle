import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/posture.dart';
import '../../models/water.dart';
import '../../providers/auth_provider.dart';
import '../../providers/dependency_providers.dart';
import '../../providers/device_provider.dart';
import '../../providers/drink_provider.dart';
import '../../providers/posture_provider.dart';
import '../../providers/reminder_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/user_provider.dart';
import '../../providers/water_provider.dart';
import '../../router/route_paths.dart';
import '../../screens/auth/auth_common.dart';
import '../../theme/app_layout.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_tokens.dart';
import '../../theme/app_type.dart';
import '../../utils/copywriting.dart';
import '../../utils/date_formats.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/mascot_view.dart';
import '../../widgets/press_scale.dart';
import '../../widgets/ring_progress.dart';
import '../../widgets/sparkline.dart';
import '../../widgets/sketch/blueprint.dart';
import '../../widgets/sketch/hand_number.dart';
import '../../widgets/sketch/sketch_box.dart';
import '../../widgets/sketch/sticky_note.dart';
import '../../widgets/sketch/washi_tape.dart';
import '../../widgets/status_banner.dart';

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
    final now = ref.watch(clockProvider).now();

    final today = drink.days.last;
    final unbound = !device.paired;
    final empty =
        unbound ||
        (today.isEmpty && posture.day.checks == 0 && water.readings.isEmpty);
    final offline = !device.online;
    final goal = settings.drinkGoal;
    final count = empty ? 0 : today.drankCount;
    final totalMl = empty ? 0 : today.totalMl;
    final lastDrank = empty ? null : today.lastDrankEvent;
    final currentWater = empty ? null : water.current;
    final postureChecks = empty ? 0 : posture.day.checks;
    final postureAvg = empty ? 0 : posture.day.avgScore;
    final postureUpright = empty ? 0 : posture.day.uprightCount;
    final postureSlouch = empty ? 0 : posture.day.slouchCount;
    final reminderCount = empty ? 0 : reminder.summary.todayCount;
    final nextReminder = empty ? '--' : reminder.summary.nextAtLabel;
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

    final offlineBanner = ref.watch(statusBannerVisibleProvider);
    return AppPageScaffold(
      wavyDivider: !offlineBanner,
      title: user.name.isEmpty
          ? user.greeting(now)
          : '${user.greeting(now)}，${user.name}',
      showBack: false,
      trailing: _HeaderIcon(
        icon: AppIcons.plus,
        label: '添加设备',
        onTap: () => requireLoginOr(
          context,
          loggedIn: ref.read(authProvider).isLoggedIn,
          next: RoutePaths.addDevice,
          onLoggedIn: () => context.push(RoutePaths.addDevice),
        ),
      ),
      children: [
        Row(
          children: [
            Text(
              '${formatMonthDay(now)} ${formatWeekday(now)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Spacer(),
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: (offline ? tokens.warn : tokens.good).withValues(
                    alpha: 0.35,
                  ),
                  width: 1.2,
                ),
              ),
              alignment: Alignment.center,
              child: Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: offline ? tokens.warn : tokens.good,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              unbound ? '未绑定' : (offline ? '设备离线' : '设备在线'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 10),
        _DrinkProgressCard(
          count: count,
          goal: goal,
          totalMl: totalMl,
          remainingMl: device.waterRemainingMl,
          capacityMl: device.bottleCapacityMl,
          lastDrankLabel: lastDrank?.timeLabel,
          empty: empty,
          onTap: () => context.go(RoutePaths.drink),
        ),
        const SizedBox(height: 10),
        _Roast(
          text: roastText,
          offline: offline,
          onDrink: () => context.go(RoutePaths.drink),
          onPosture: () => context.go(RoutePaths.posture),
        ),
        const SizedBox(height: 8),
        _VibeInfoCards(
          currentWater: currentWater,
          waterHistory: water.readings,
          postureChecks: postureChecks,
          postureAvg: postureAvg,
          postureUpright: postureUpright,
          postureSlouch: postureSlouch,
          recentPostures: posture.day.recent(7).reversed.toList(),
          onPosture: () => context.go(RoutePaths.posture),
          onWater: () => context.push(RoutePaths.water),
          tdsActive: device.tdsActive,
        ),
        const SizedBox(height: 12),
        AppButton(
          label: unbound ? '还没有绑定设备' : (offline ? '设备离线，测不了' : '测一次水质'),
          onPressed: (unbound || offline)
              ? null
              : () => context.push('${RoutePaths.water}?autostart=1'),
          expand: true,
        ),
        const SizedBox(height: 10),
        PressScale(
          onTap: () => context.go(RoutePaths.settings),
          child: Text(
            '${empty ? '今天还没提醒' : '今天提醒过 $reminderCount 次'} · '
            '下次 $nextReminder',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: tokens.sub, height: 1.4),
          ),
        ),
        const SizedBox(height: 4),
        PressScale(
          onTap: () => context.push(RoutePaths.device),
          child: Text(
            unbound
                ? '还没有绑定设备 · 点这里添加'
                : '${device.name} ${offline ? '离线' : '在线'} · '
                      '音量 ${settings.muted ? '静音' : settings.volume} · '
                      '${device.lastHeartbeatLabel}同步',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: tokens.sub, height: 1.4),
          ),
        ),
      ],
    );
  }
}

class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final String icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      button: true,
      label: label,
      child: PressScale(
        onTap: onTap,
        child: SizedBox(
          width: AppSize.minTap,
          height: AppSize.minTap,
          // 命中区固定 44pt，图标右对齐，让加号的视觉右缘与 20pt 内容边距对齐。
          child: Align(
            alignment: Alignment.centerRight,
            child: AppIcon(icon, size: 22, color: tokens.accent),
          ),
        ),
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
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MascotView(
          size: 54,
          mood: offline ? MascotMood.offline : MascotMood.smug,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: StickyNote(
                  seed: 12,
                  tapeColor: tokens.tapeWarm,
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: tokens.fg,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _QuickReply(label: '看喝水记录', primary: true, onTap: onDrink),
                  const SizedBox(width: 8),
                  _QuickReply(label: '去查坐姿', primary: false, onTap: onPosture),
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
      child: SizedBox(
        height: 40,
        child: Center(
          child: SketchBox(
            fill: primary ? tokens.accent : tokens.card,
            stroke: primary
                ? tokens.fg.withValues(alpha: 0.42)
                : tokens.fg.withValues(alpha: 0.3),
            strokeWidth: 1.0,
            radius: 12,
            seed: 6,
            shadow: primary,
            doubleStroke: false,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: primary ? FontWeight.w500 : FontWeight.w400,
                color: primary ? tokens.accentInk : tokens.sub,
                height: 1.1,
              ),
            ),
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
    final progress = goal <= 0 ? 0.0 : (count / goal).clamp(0.0, 1.0);
    final percent = (progress * 100).round();
    final done = goal > 0 && count >= goal;
    final chipTone = empty
        ? AppChipTone.gray
        : (done ? AppChipTone.good : AppChipTone.warn);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        TechHud(
          inset: 5,
          arm: 9,
          child: AppCard(
            onTap: onTap,
            padding: const EdgeInsets.fromLTRB(18, 14, 16, 14),
            child: Column(
              children: [
                Row(
                  children: [
                    Text('今日喝水', style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(width: 6),
                    TechTag('TARGET $goal'),
                    const Spacer(),
                    AppChip(
                      label: empty ? '还没开始' : '完成 $percent%',
                      tone: chipTone,
                    ),
                    const SizedBox(width: 4),
                    AppIcon(AppIcons.chevronRight, size: 14, color: tokens.sub),
                  ],
                ),
                const SizedBox(height: 10),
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
                                builder: (context, animatedCount, _) =>
                                    HandNumber(
                                      '$animatedCount',
                                      style: AppType.metricXL,
                                      color: tokens.fg,
                                    ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: Text(
                                  ' / $goal 次',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.sub,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            empty
                                ? '还没记录'
                                : '$totalMl ml'
                                      '${lastDrankLabel == null ? '' : ' · 最近 $lastDrankLabel'}',
                            style: TextStyle(fontSize: 11.5, color: tokens.sub),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    StatRing(
                      value: count,
                      target: goal,
                      size: 68,
                      showLabel: true,
                      label: '$percent%',
                      strokeWidth: 7,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Positioned(
          top: -6,
          left: 22,
          child: WashiTape(color: tokens.tapeWarm, width: 44, seed: 4),
        ),
      ],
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
    this.tdsActive = true,
  });

  final WaterReading? currentWater;
  final List<WaterReading> waterHistory;

  /// false = TDS 探头不在水里（暂未开启检测）。
  final bool tdsActive;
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
          tdsActive: tdsActive,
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
    this.tdsActive = true,
  });

  final WaterReading? currentWater;
  final List<WaterReading> history;
  final VoidCallback onTap;

  /// false = TDS 探头不在水里（暂未开启检测）。
  final bool tdsActive;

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
      padding: const EdgeInsets.fromLTRB(18, 12, 16, 12),
      child: Column(
        children: [
          Row(
            children: [
              Text('最近水质', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(width: 6),
              const TechTag('TDS'),
              const Spacer(),
              if (!tdsActive)
                const AppChip(label: '暂未检测')
              else if (water != null)
                AppChip(label: grade!.label, tone: chipTone),
              const SizedBox(width: 4),
              AppIcon(AppIcons.chevronRight, size: 14, color: tokens.sub),
            ],
          ),
          const SizedBox(height: 4),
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
                          style:
                              (water == null
                                      ? AppType.metricS
                                      : AppType.metricM)
                                  .copyWith(color: tokens.fg),
                        ),
                        if (water != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 1),
                            child: Text(
                              ' ppm',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: tokens.sub,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      tdsActive
                          ? (water?.dateLabel ?? '把探头放进水里再测')
                          : (water == null
                                ? 'TDS 暂未开启检测'
                                : '最近一次 · ${water.dateLabel}'),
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
          const SizedBox(height: 4),
          _CommentLine(text: _waterComment(grade), color: commentFg),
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
    final commentFg = !hasData
        ? tokens.sub
        : (slouchCount > 0 ? tokens.warnInk : tokens.goodInk);
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(18, 12, 16, 12),
      child: Column(
        children: [
          Row(
            children: [
              Text('今日坐姿', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(width: 6),
              const TechTag('POSTURE'),
              const Spacer(),
              AppChip(
                label: hasData ? '不够直 $slouchCount 次' : '今天还没查',
                tone: !hasData
                    ? AppChipTone.gray
                    : (slouchCount > 0 ? AppChipTone.warn : AppChipTone.good),
              ),
              const SizedBox(width: 4),
              AppIcon(AppIcons.chevronRight, size: 14, color: tokens.sub),
            ],
          ),
          const SizedBox(height: 4),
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
                            fontWeight: FontWeight.w500,
                            color: tokens.sub,
                          ),
                        ),
                        Text(
                          hasData ? '$avgScore' : '--',
                          style: AppType.metricM.copyWith(color: tokens.fg),
                        ),
                        Text(
                          ' 分',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: tokens.sub,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      hasData
                          ? '抽查 $checks 次 · 坐姿良好 $uprightCount 次'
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
          const SizedBox(height: 4),
          _CommentLine(
            text: _postureComment(checks: checks, slouchCount: slouchCount),
            color: commentFg,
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

class _CommentLine extends StatelessWidget {
  const _CommentLine({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: MascotView(size: 16),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 11.5, height: 1.45, color: color),
          ),
        ),
      ],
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
  if (slouchCount > 0) return '又不够直了。现在坐直，未来才不驼背哦。';
  return '坐得挺直，继续保持，别三分钟热度。';
}
