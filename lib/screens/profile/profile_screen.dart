import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../providers/device_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';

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
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tokens.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  _initial(user?.label ?? '?'),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: tokens.accent,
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
        const AppSectionLabel('资料'),
        AppList(
          children: [
            AppListRow(
              title: '昵称',
              subtitle: user?.label ?? '',
              showChevron: true,
              onTap: () => context.push(RoutePaths.nickname),
              isLast: true,
            ),
          ],
        ),
        const AppSectionLabel('账号安全'),
        AppList(
          children: [
            AppListRow(
              title: '重置密码',
              subtitle: email.isEmpty ? '通过邮箱验证码重置' : '验证码发送到 $email',
              showChevron: true,
              onTap: () => context.push(RoutePaths.resetPassword),
              isLast: true,
            ),
          ],
        ),
        const AppSectionLabel('账号'),
        AppList(
          children: [
            AppListRow(
              title: '退出登录',
              subtitle: '清空本机缓存，回到登录页',
              trailing: Icon(
                CupertinoIcons.square_arrow_right,
                size: 18,
                color: tokens.bad,
              ),
              onTap: () => _logout(context, ref),
              isLast: true,
            ),
          ],
        ),
      ],
    );
  }

  String _initial(String label) {
    if (label.isEmpty) return '?';
    return label.characters.first.toUpperCase();
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('退出登录？'),
        content: const Text('会清空本机的设备绑定和缓存，需要用账号重新登录。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(deviceProvider.notifier).clearLocal();
    await ref.read(authProvider.notifier).logout();
    if (context.mounted) context.go(RoutePaths.login);
  }
}
