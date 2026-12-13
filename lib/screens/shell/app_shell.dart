import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../theme/app_tokens.dart';
import '../../widgets/press_scale.dart';
import '../../widgets/status_banner.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Scaffold(
      backgroundColor: tokens.screenBg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const StatusBannerHost(),
            Expanded(child: navigationShell),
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
    (Icons.home_outlined, Icons.home_rounded, '首页'),
    (Icons.water_drop_outlined, Icons.water_drop, '喝水'),
    (Icons.accessibility_new, Icons.accessibility_new_rounded, '坐姿'),
    (Icons.notifications_none, Icons.notifications, '提醒'),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bar = Container(
      decoration: BoxDecoration(
        color: tokens.isMinimal
            ? tokens.card
            : Colors.white.withValues(alpha: 0.86),
        border: Border(
          top: BorderSide(color: tokens.line, width: 0.5),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: List.generate(_items.length, (index) {
              final selected = navigationShell.currentIndex == index;
              final (icon, selectedIcon, label) = _items[index];
              return Expanded(
                child: PressScale(
                  onTap: () => navigationShell.goBranch(
                    index,
                    initialLocation: index == navigationShell.currentIndex,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        selected ? selectedIcon : icon,
                        size: 24,
                        color: selected ? tokens.accent : tokens.sub,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: selected ? tokens.accent : tokens.sub,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );

    if (tokens.isMinimal) return bar;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: bar,
      ),
    );
  }
}
