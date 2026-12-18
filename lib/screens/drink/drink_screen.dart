import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/drink.dart';
import '../../providers/drink_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/app_tokens.dart';
import '../../utils/copywriting.dart';
import '../../utils/date_formats.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/ring_progress.dart';
import '../../widgets/sketch/blueprint.dart';
import '../../widgets/sketch/hand_number.dart';
import '../../widgets/week_bars.dart';
import '../../widgets/status_banner.dart';

class DrinkScreen extends ConsumerWidget {
  const DrinkScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(drinkProvider);
    final settings = ref.watch(settingsProvider);
    final selected = state.selectedDay;
    final isToday = state.selectedIndex == state.todayIndex;
    final goal = isToday ? settings.drinkGoal : selected.goalAtDay;
    final empty = selected.isEmpty;
    final count = empty ? 0 : selected.drankCount;
    final totalMl = empty ? 0 : selected.totalMl;
    final weekCounts = [...state.weekCounts];

    final offlineBanner =
        ref.watch(statusBannerVisibleProvider);
    return AppPageScaffold(
      wavyDivider: !offlineBanner,
      title: '喝水记录',
      showBack: false,
      children: [
        _DateNav(
          date: selected.date,
          isToday: isToday,
          canGoBack: state.canGoBack,
          canGoForward: state.canGoForward,
          onBack: () => ref.read(drinkProvider.notifier).goBack(),
          onForward: () => ref.read(drinkProvider.notifier).goForward(),
          onToday: () => ref
              .read(drinkProvider.notifier)
              .setSelectedIndex(state.todayIndex),
        ),
        const SizedBox(height: 10),
        _SummaryCard(count: count, goal: goal, totalMl: totalMl, empty: empty),
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('最近 7 天', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 14),
              WeekBars(
                counts: weekCounts,
                selectedIndex: state.selectedIndex,
                labels: [
                  for (final day in state.days) formatWeekdayShort(day.date),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _MiniStat(label: '次数', value: '$count', suffix: '次'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MiniStat(label: '总量', value: '$totalMl', suffix: 'ml'),
            ),
          ],
        ),
        const AppSectionLabel('记录'),
        if (empty)
          const AppCard(
            child: EmptyState(
              title: Copywriting.drinkEmptyTitle,
              body: Copywriting.drinkEmptyBody,
              hint: Copywriting.drinkEmptyHint,
              illustration: 'assets/art/illustrations/hero_water.png',
            ),
          )
        else
          AppList(
            children: [
              for (var i = 0; i < selected.sortedEvents.length; i++)
                AppListRow(
                  title: selected.sortedEvents[i].bodyLabel,
                  subtitle: selected.sortedEvents[i].timeLabel,
                  isLast: i == selected.sortedEvents.length - 1,
                  trailing: AppChip(
                    label: selected.sortedEvents[i].chipLabel,
                    tone: switch (selected.sortedEvents[i].type) {
                      DrinkEventType.drank => AppChipTone.good,
                      DrinkEventType.refill => AppChipTone.blue,
                      DrinkEventType.missed => AppChipTone.gray,
                      DrinkEventType.away => AppChipTone.gray,
                    },
                  ),
                ),
            ],
          ),
        const SizedBox(height: 16),
        Text(
          '完成度 = 今天「喝了」次数 ÷ 目标 $goal；只有「喝了」计次。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _DateNav extends StatelessWidget {
  const _DateNav({
    required this.date,
    required this.isToday,
    required this.canGoBack,
    required this.canGoForward,
    required this.onBack,
    required this.onForward,
    required this.onToday,
  });

  final DateTime date;
  final bool isToday;
  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          _Arrow(icon: AppIcons.chevronLeft, enabled: canGoBack, onTap: onBack),
          Expanded(
            child: Center(
              child: Text(
                '${formatMonthDay(date)} ${formatWeekday(date)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          if (isToday)
            const SizedBox(width: 44)
          else
            GestureDetector(
              onTap: onToday,
              behavior: HitTestBehavior.opaque,
              child: Semantics(
                button: true,
                label: '回到今天',
                child: SizedBox(
                  height: 44,
                  child: Center(
                    child: Text(
                      '今天',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: tokens.accentText,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          _Arrow(
            icon: AppIcons.chevronRight,
            enabled: canGoForward,
            onTap: onForward,
          ),
        ],
      ),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final String icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      button: true,
      enabled: enabled,
      label: icon == AppIcons.chevronLeft ? '前一天' : '后一天',
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: AppIcon(
            icon,
            size: 22,
            color: enabled ? tokens.fg : tokens.line,
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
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
    final remaining = math.max(goal - count, 0);

    return TechHud(
      inset: 5,
      arm: 10,
      child: AppCard(
      child: Row(
        children: [
          StatRing(value: count, target: goal, size: 84),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count 次 · $totalMl ml',
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w500,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  empty ? '还没开始' : '目标 $goal 次 · 差 $remaining 次',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    AppChip(
                      label: empty
                          ? '还没开始'
                          : (count >= goal
                                ? '已达标'
                                : '完成 ${(count / goal * 100).round()}%'),
                      tone: count >= goal ? AppChipTone.good : AppChipTone.blue,
                    ),
                    const SizedBox(width: 8),
                    TechTag('${(count / goal * 100).clamp(0, 999).round()}%'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.suffix,
  });

  final String label;
  final String value;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              HandNumber(
                value,
                style: const TextStyle(fontSize: 26, height: 1.0),
                color: tokens.fg,
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  suffix,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TechDivider(
            color: tokens.techLine.withValues(alpha: 0.4),
            height: 7,
          ),
        ],
      ),
    );
  }
}
