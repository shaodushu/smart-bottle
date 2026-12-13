import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/drink.dart';
import '../../providers/debug_provider.dart';
import '../../providers/drink_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/app_tokens.dart';
import '../../utils/copywriting.dart';
import '../../utils/date_formats.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_large_title.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/ring_progress.dart';
import '../../widgets/week_bars.dart';

class DrinkScreen extends ConsumerWidget {
  const DrinkScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final state = ref.watch(drinkProvider);
    final settings = ref.watch(settingsProvider);
    final debug = ref.watch(debugProvider);
    final selected = state.selectedDay;
    final isToday = state.selectedIndex == state.todayIndex;
    final goal = isToday ? settings.drinkGoal : selected.goalAtDay;
    final empty = debug.emptyToday || selected.isEmpty;
    final count = empty ? 0 : selected.drankCount;
    final totalMl = empty ? 0 : selected.totalMl;
    final weekCounts = [...state.weekCounts];
    if (debug.emptyToday && weekCounts.isNotEmpty) {
      weekCounts[weekCounts.length - 1] = 0;
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
      children: [
        const AppLargeTitle(
          '喝水记录',
          padding: EdgeInsets.fromLTRB(0, 10, 0, 0),
        ),
        _DateNav(
          date: selected.date,
          canGoBack: state.canGoBack,
          canGoForward: state.canGoForward,
          onBack: () => ref.read(drinkProvider.notifier).goBack(),
          onForward: () => ref.read(drinkProvider.notifier).goForward(),
        ),
        const SizedBox(height: 10),
        _SummaryCard(count: count, goal: goal, totalMl: totalMl, empty: empty),
        if (!tokens.isMinimal) ...[
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('本周', style: Theme.of(context).textTheme.titleSmall),
                    const Spacer(),
                    const AppChip(label: '较上周 +2 次', tone: AppChipTone.blue),
                  ],
                ),
                const SizedBox(height: 14),
                WeekBars(
                  counts: weekCounts,
                  selectedIndex: state.selectedIndex,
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
        ],
        const AppSectionLabel('记录'),
        if (empty)
          const AppCard(
            child: EmptyState(
              title: Copywriting.drinkEmptyTitle,
              body: Copywriting.drinkEmptyBody,
              hint: Copywriting.drinkEmptyHint,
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
          '达标口径：完成度 = 今天「喝了」次数 ÷ 目标 $goal。'
          '「没喝到 / 加水 / 离开」都不计次，所以端起来很多次、进度也可能不动。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _DateNav extends StatelessWidget {
  const _DateNav({
    required this.date,
    required this.canGoBack,
    required this.canGoForward,
    required this.onBack,
    required this.onForward,
  });

  final DateTime date;
  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback onBack;
  final VoidCallback onForward;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          _Arrow(icon: Icons.chevron_left, enabled: canGoBack, onTap: onBack),
          Expanded(
            child: Center(
              child: Text(
                '${formatMonthDay(date)} ${formatWeekday(date)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          _Arrow(
            icon: Icons.chevron_right,
            enabled: canGoForward,
            onTap: onForward,
          ),
          if (tokens.isMinimal) const SizedBox(width: 4),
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

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return GestureDetector(
      onTap: enabled ? onTap : null,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Icon(icon, size: 24, color: enabled ? tokens.fg : tokens.line),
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
    final tokens = context.tokens;
    final remaining = math.max(goal - count, 0);
    if (tokens.isMinimal) {
      return AppCard(
        flat: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$count 次 · $totalMl ml · 目标 $goal 次',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: tokens.fg,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              empty ? '还没开始' : '差 $remaining 次',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    return AppCard(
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
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  empty ? '还没开始' : '目标 $goal 次 · 差 $remaining 次',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                AppChip(
                  label: empty
                      ? '还没开始'
                      : (count >= goal
                            ? '已达标'
                            : '完成 ${(count / goal * 100).round()}%'),
                  tone: count >= goal ? AppChipTone.good : AppChipTone.blue,
                ),
              ],
            ),
          ),
        ],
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
              Text(
                value,
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: tokens.fg,
                  height: 1,
                ),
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
        ],
      ),
    );
  }
}
