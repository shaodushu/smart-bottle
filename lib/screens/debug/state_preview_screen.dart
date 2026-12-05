import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/debug_provider.dart';
import '../../providers/settings_provider.dart';
import '../../router/route_paths.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';

class StatePreviewScreen extends ConsumerWidget {
  const StatePreviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debug = ref.read(debugProvider.notifier);

    return PageScaffold(
      title: '状态预览',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          Text(
            'S1–S7 与失败路径。调试覆盖不持久化，重启恢复；可组合查看。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const AppSectionLabel('状态稿'),
          _StateCard(
            title: 'S1 首日空态',
            description: '首页 0/8、坐姿与水质空态，mascot 变灰。',
            onView: () {
              debug.setEmptyToday(true);
              context.go(RoutePaths.home);
            },
          ),
          _StateCard(
            title: 'S2 设备离线',
            description: '全局黄条，数据灰显，测量/抽查禁用。',
            onView: () {
              debug.setForceOffline(true);
              context.go(RoutePaths.home);
            },
          ),
          _StateCard(
            title: 'S3 演示模式',
            description: '全局橙条；抽查 1 分钟、提醒 2 分钟。',
            onView: () {
              ref.read(settingsProvider.notifier).setDemoMode(true);
              context.go(RoutePaths.home);
            },
          ),
          _StateCard(
            title: 'S4 测量中 / 超时',
            description: '进入水质页自动测量；3 秒后按要求显示超时。',
            onView: () {
              debug.setMeasureFailure(timeout: true, invalid: false);
              context.push('${RoutePaths.water}?autostart=1');
            },
          ),
          _StateCard(
            title: 'S5 配网失败',
            description: '进入配网页，点连接后 2.5 秒失败；表单保留可重试。',
            onView: () {
              debug.setForcePairingFailure(true);
              context.push(RoutePaths.addDevice);
            },
          ),
          _StateCard(
            title: 'S6 语音审核失败',
            description: '进入语音页，试听后保存；审核失败，文字保留。',
            onView: () {
              debug.setForceVoiceReviewFailure(true);
              context.push('${RoutePaths.voice}?scene=drink');
            },
          ),
          _StateCard(
            title: 'S7 喝水空态',
            description: '喝水页 0 次 / 0 ml，空杯说明。',
            onView: () {
              debug.setEmptyToday(true);
              context.go(RoutePaths.drink);
            },
          ),
          const AppSectionLabel('重置'),
          AppButton(
            label: '重置演示数据与覆盖',
            variant: AppButtonVariant.ghost,
            expand: true,
            onPressed: () {
              debug.reset();
              ref.read(settingsProvider.notifier).setDemoMode(false);
              showAppToast(context, '已重置调试覆盖');
            },
          ),
        ],
      ),
    );
  }
}

class _StateCard extends StatelessWidget {
  const _StateCard({
    required this.title,
    required this.description,
    required this.onView,
  });

  final String title;
  final String description;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 80,
              child: AppButton(
                label: '查看',
                variant: AppButtonVariant.soft,
                height: 38,
                onPressed: onView,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
