import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'app_nav_bar.dart';
import 'status_banner.dart';

class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.child,
    this.showBack = true,
    this.actions = const [],
    this.onBack,
    this.bottomNavigationBar,
    this.largeTitle = true,
  });

  final String title;
  final Widget child;
  final bool showBack;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final Widget? bottomNavigationBar;

  /// iOS 式大标题。极简模式仍使用紧凑标题栏，保持两套视觉各自完整。
  final bool largeTitle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final showLarge = largeTitle && !tokens.isMinimal;
    final hasBar = showBack || actions.isNotEmpty;

    return Scaffold(
      backgroundColor: tokens.screenBg,
      body: SafeArea(
        bottom: bottomNavigationBar == null,
        child: Column(
          children: [
            const StatusBannerHost(),
            if (hasBar)
              AppNavBar(
                title: showLarge ? '' : title,
                showBack: showBack,
                actions: actions,
                onBack: onBack,
              ),
            if (showLarge)
              Padding(
                padding: EdgeInsets.fromLTRB(18, hasBar ? 0 : 16, 18, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6,
                      height: 1.15,
                      color: tokens.fg,
                    ),
                  ),
                ),
              ),
            Expanded(child: child),
          ],
        ),
      ),
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}
