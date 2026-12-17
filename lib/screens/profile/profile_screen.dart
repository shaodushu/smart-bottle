import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../providers/device_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/sketch/sketch_box.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final auth = ref.watch(authProvider);
    final user = auth.user;
    final email = user?.email ?? '';

    return AppPageScaffold(
      title: '个人资料',
      children: [
        AppCard(
          child: Row(
            children: [
              SizedBox(
                width: 46,
                height: 46,
                child: SketchBox(
                  fill: tokens.accentSoft,
                  stroke: tokens.accent.withValues(alpha: 0.55),
                  strokeWidth: 1.4,
                  radius: 23,
                  seed: 6,
                  shadow: false,
                  doubleStroke: false,
                  child: Center(
                    child: Text(
                      user?.avatar.isNotEmpty == true
                          ? user!.avatar
                          : _initial(user?.label ?? '?'),
                      style: TextStyle(
                        fontSize: user?.avatar.isNotEmpty == true ? 24 : 18,
                        fontWeight: FontWeight.w500,
                        color: tokens.accentText,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user?.label ?? '未登录',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(email, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
        const AppSectionLabel('账号'),
        AppList(
          children: [
            AppListRow(
              title: '退出登录',
              subtitle: '清空本机缓存，回到登录页',
              trailing: AppIcon(
                AppIcons.squareArrowRight,
                size: 18,
                color: tokens.bad,
              ),
              onTap: () => _logout(context, ref),
              isLast: true,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          '昵称和头像由系统随机分配，无需手动设置。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  String _initial(String label) {
    if (label.isEmpty) return '?';
    return label.characters.first.toUpperCase();
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: '退出登录？',
      message: '会清空本机的设备绑定和缓存，需要用账号重新登录。',
      confirmLabel: '退出',
      destructive: true,
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(deviceProvider.notifier).clearLocal();
    await ref.read(authProvider.notifier).logout();
    if (context.mounted) context.go(RoutePaths.login);
  }
}
