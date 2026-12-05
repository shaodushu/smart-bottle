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
  });

  final String title;
  final Widget child;
  final bool showBack;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final Widget? bottomNavigationBar;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Scaffold(
      backgroundColor: tokens.screenBg,
      body: SafeArea(
        bottom: bottomNavigationBar == null,
        child: Column(
          children: [
            const StatusBannerHost(),
            AppNavBar(
              title: title,
              showBack: showBack,
              actions: actions,
              onBack: onBack,
            ),
            Expanded(child: child),
          ],
        ),
      ),
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}
