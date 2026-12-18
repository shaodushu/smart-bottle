import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/bootstrap_provider.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/sketch/paper_background.dart';
import '../../widgets/sketch/wavy_divider.dart';
import '../../widgets/status_banner.dart';

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final bootstrap = ref.watch(bootstrapProvider);
    final firstLoad = bootstrap.loading && bootstrap.serverTime == null;

    return Scaffold(
      backgroundColor: tokens.screenBg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const StatusBannerHost(),
            if (bootstrap.error != null)
              StatusBanner(
                text: '同步失败，数据显示可能不是最新。',
                tone: BannerTone.danger,
                actionLabel: '重试',
                onAction: () => ref.read(bootstrapProvider.notifier).refresh(),
              ),
            if (bootstrap.loading)
              SizedBox(
                height: 2,
                child: LinearProgressIndicator(
                  minHeight: 2,
                  color: tokens.accent,
                  backgroundColor: tokens.line,
                ),
              ),
            Expanded(
              child: firstLoad
                  ? const Center(child: CupertinoActivityIndicator(radius: 14))
                  : navigationShell,
            ),
          ],
        ),
      ),
      bottomNavigationBar: _AppBottomNav(navigationShell: navigationShell),
    );
  }
}

class _TabItem {
  const _TabItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final String icon;
  final String activeIcon;
}

class _AppBottomNav extends StatelessWidget {
  const _AppBottomNav({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const _items = [
    _TabItem(label: '首页', icon: AppIcons.home, activeIcon: AppIcons.homeFill),
    _TabItem(label: '喝水', icon: AppIcons.drop, activeIcon: AppIcons.dropFill),
    _TabItem(
      label: '坐姿',
      icon: AppIcons.posture,
      activeIcon: AppIcons.postureFill,
    ),
    _TabItem(
      label: '我的',
      icon: AppIcons.profile,
      activeIcon: AppIcons.profileFill,
    ),
  ];

  void _select(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return PaperBackground(
      showGrid: false,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            WavyDivider(color: tokens.line, seed: 11, thickness: 0.8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                children: [
                  for (var i = 0; i < _items.length; i++)
                    Expanded(
                      child: _TabButton(
                        item: _items[i],
                        active: i == navigationShell.currentIndex,
                        index: i,
                        onTap: () => _select(i),
                      ),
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

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.item,
    required this.active,
    required this.index,
    required this.onTap,
  });

  final _TabItem item;
  final bool active;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final color = active ? tokens.accent : tokens.sub;
    final label = Text(
      item.label,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: active ? FontWeight.w500 : FontWeight.w400,
        color: color,
        height: 1.15,
      ),
    );
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          height: 52,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(
                active ? item.activeIcon : item.icon,
                size: 23,
                color: color,
              ),
              const SizedBox(height: 3),
              label,
              const SizedBox(height: 3),
              // 选中态用一个小圆点指示器，替代荧光笔底纹，减少装饰噪音。
              AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                width: active ? 14 : 0,
                height: 3,
                decoration: BoxDecoration(
                  color: tokens.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
