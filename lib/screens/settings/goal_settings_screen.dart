import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/settings_provider.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_stepper.dart';
import '../../widgets/app_toast.dart';

/// 目标设置二级页：只改“每天喝几次”，不再把步进器塞进“我的”列表里。
class GoalSettingsScreen extends ConsumerWidget {
  const GoalSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final tokens = context.tokens;

    return AppPageScaffold(
      title: '目标',
      children: [
        const AppSectionLabel('喝水目标'),
        AppCard(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('每天喝几次', style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 4),
              Text(
                '目标只影响从今天起的统计，不会回改历史。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppStepper(
                    value: settings.drinkGoal,
                    min: 4,
                    max: 16,
                    suffix: ' 次',
                    onChanged: (value) => _apply(
                      context,
                      ref.read(settingsProvider.notifier).setDrinkGoal(value),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '从 4 到 16 次；调高后，首页的完成度按新目标计算。',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: tokens.sub),
        ),
      ],
    );
  }

  Future<void> _apply(BuildContext context, Future<String?> future) async {
    final message = await future;
    if (message != null && context.mounted) {
      showAppToast(context, message);
    }
  }
}
