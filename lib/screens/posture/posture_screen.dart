import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/posture.dart';
import '../../providers/debug_provider.dart';
import '../../providers/dependency_providers.dart';
import '../../providers/posture_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/app_tokens.dart';
import '../../utils/copywriting.dart';
import '../../utils/date_formats.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_nav_bar.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/empty_state.dart';

class PostureScreen extends ConsumerWidget {
  const PostureScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final state = ref.watch(postureProvider);
    final settings = ref.watch(settingsProvider);
    final debug = ref.watch(debugProvider);
    final now = ref.watch(clockProvider).now();
    final day = state.day;
    final recent = day.recent(10);
    final empty = debug.emptyToday || day.records.isEmpty;
    final checks = empty ? 0 : day.checks;
    final upright = empty ? 0 : day.uprightCount;
    final avg = empty ? 0 : day.avgScore;
    final nextLabel = settings.demoMode ? '1 分钟' : formatClock(state.nextAt);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      children: [
        AppNavBar(
          title: '坐姿记录',
          showBack: false,
          actions: [
            GestureDetector(
              onTap: state.checking ? null : () => _checkNow(context, ref),
              behavior: HitTestBehavior.opaque,
              child: Text(
                state.checking ? '抽查中…' : '下次 $nextLabel',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.accent,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${formatMonthDay(now)} · 只列有人在场的抽查',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        AppCard(
          child: Row(
            children: [
              Expanded(
                child: _Stat(label: '今天抽查', value: '$checks', suffix: '次'),
              ),
              _Divider(tokens: tokens),
              Expanded(
                child: _Stat(label: '坐直', value: '$upright', suffix: '次'),
              ),
              _Divider(tokens: tokens),
              Expanded(
                child: _Stat(label: '平均分', value: '$avg', suffix: '分'),
              ),
            ],
          ),
        ),
        const AppSectionLabel('最近 10 次有效抽查'),
        if (empty)
          const AppCard(
            child: EmptyState(
              title: '今天还没查过',
              body: '到点我自己看，你不用管。',
              hint: '无人轮次不会出现在这里。',
            ),
          )
        else
          AppList(
            children: [
              for (var i = 0; i < recent.length; i++)
                AppListRow(
                  title: recent[i].result.label,
                  subtitle: recent[i].timeLabel,
                  isLast: i == recent.length - 1,
                  trailing: AppChip(
                    label: '${recent[i].score} 分',
                    tone: recent[i].result == PostureResult.upright
                        ? AppChipTone.good
                        : AppChipTone.bad,
                  ),
                ),
            ],
          ),
        const SizedBox(height: 16),
        _Roast(text: Copywriting.postureRoast),
        const SizedBox(height: 14),
        Text(
          '只列有人在场的抽查，无人轮次不显示。记录≠提醒：含胸会写进记录，'
          '但只有「连续两轮含胸」才出声。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Future<void> _checkNow(BuildContext context, WidgetRef ref) async {
    final message = await ref.read(postureProvider.notifier).checkNow();
    if (message != null && context.mounted) {
      showAppToast(context, message);
    }
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.suffix});

  final String label;
  final String value;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: tokens.fg,
                height: 1,
              ),
            ),
            const SizedBox(width: 3),
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(suffix, style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        ),
      ],
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider({required this.tokens});

  final AppTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 38, color: tokens.line);
  }
}

class _Roast extends StatelessWidget {
  const _Roast({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    if (tokens.isMinimal) {
      return Container(
        padding: const EdgeInsets.only(left: 10),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: tokens.fg, width: 2)),
        ),
        child: Text(
          text,
          style: TextStyle(fontSize: 13, height: 1.6, color: tokens.fg),
        ),
      );
    }
    return AppCard(
      child: Row(
        children: [
          Icon(Icons.chat_bubble_outline, size: 18, color: tokens.orange),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, height: 1.5, color: tokens.fg),
            ),
          ),
        ],
      ),
    );
  }
}
