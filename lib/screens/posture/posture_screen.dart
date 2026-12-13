import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/posture.dart';
import '../../providers/dependency_providers.dart';
import '../../providers/posture_provider.dart';
import '../../theme/app_tokens.dart';
import '../../utils/copywriting.dart';
import '../../utils/date_formats.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/mascot_view.dart';

class PostureScreen extends ConsumerWidget {
  const PostureScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final state = ref.watch(postureProvider);
    final now = ref.watch(clockProvider).now();
    final day = state.day;
    final recent = day.recent(10);
    final empty = day.records.isEmpty;
    final checks = empty ? 0 : day.checks;
    final upright = empty ? 0 : day.uprightCount;
    final avg = empty ? 0 : day.avgScore;
    final nextLabel = formatClock(state.nextAt);

    return AppPageScaffold(
      title: '坐姿记录',
      showBack: false,
      children: [
        Text(
          '${formatMonthDay(now)} · 只列有人在场的抽查',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        SizedBox(
          height: 44,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                '下次 $nextLabel',
                style: TextStyle(fontSize: 13, color: tokens.sub),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: state.checking ? null : () => _checkNow(context, ref),
                behavior: HitTestBehavior.opaque,
                child: Semantics(
                  button: true,
                  enabled: !state.checking,
                  label: '现在抽查坐姿',
                  child: SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        if (state.checking) ...[
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: tokens.accent,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          state.checking ? '抽查中…' : '现在抽查',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: state.checking ? tokens.sub : tokens.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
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
          '只列有人在场的抽查；连续两轮含胸才会出声提醒。',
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
                fontSize: 22,
                fontWeight: FontWeight.w700,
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
    return AppCard(
      child: Row(
        children: [
          const MascotView(size: 22),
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
