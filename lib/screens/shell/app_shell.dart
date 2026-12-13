import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/bootstrap_provider.dart';
import '../../theme/app_tokens.dart';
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

class _AppBottomNav extends StatelessWidget {
  const _AppBottomNav({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const _items = [
    BottomNavigationBarItem(
      icon: Icon(CupertinoIcons.house),
      activeIcon: Icon(CupertinoIcons.house_fill),
      label: '首页',
    ),
    BottomNavigationBarItem(
      icon: Icon(CupertinoIcons.drop),
      activeIcon: Icon(CupertinoIcons.drop_fill),
      label: '喝水',
    ),
    BottomNavigationBarItem(
      icon: Icon(CupertinoIcons.person),
      activeIcon: Icon(CupertinoIcons.person_fill),
      label: '坐姿',
    ),
    BottomNavigationBarItem(
      icon: Icon(CupertinoIcons.person_crop_circle),
      activeIcon: Icon(CupertinoIcons.person_crop_circle_fill),
      label: '我的',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: CupertinoTabBar(
          currentIndex: navigationShell.currentIndex,
          onTap: (index) => navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          ),
          backgroundColor: Colors.white.withValues(alpha: 0.86),
          activeColor: tokens.accent,
          inactiveColor: tokens.sub,
          iconSize: 26,
          border: Border(top: BorderSide(color: tokens.line, width: 0.5)),
          items: _items,
        ),
      ),
    );
  }
}
