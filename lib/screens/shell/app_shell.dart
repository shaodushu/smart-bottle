import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../theme/app_tokens.dart';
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
    (Icons.home_outlined, '首页'),
    (Icons.water_drop_outlined, '喝水'),
    (Icons.accessibility_new, '坐姿'),
    (Icons.notifications_none, '提醒'),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      decoration: BoxDecoration(
        color: tokens.card,
        border: Border(top: BorderSide(color: tokens.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: List.generate(_items.length, (index) {
              final selected = navigationShell.currentIndex == index;
              final (icon, label) = _items[index];
              return Expanded(
                child: GestureDetector(
                  onTap: () => navigationShell.goBranch(
                    index,
                    initialLocation: index == navigationShell.currentIndex,
                  ),
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 21,
                        color: selected ? tokens.accent : tokens.sub,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: selected
                              ? FontWeight.w800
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
  }
}
