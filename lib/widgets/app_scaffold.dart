import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_layout.dart';
import '../theme/app_tokens.dart';

/// iOS 页面骨架：大标题随滚动折叠的 Cupertino 导航栏 + sliver 内容。
class AppPageScaffold extends StatelessWidget {
  const AppPageScaffold({
    super.key,
    required this.title,
    required this.children,
    this.showBack = true,
    this.trailing,
    this.scrollController,
    this.padding = const EdgeInsets.fromLTRB(
      AppSpace.page,
      AppSpace.xs,
      AppSpace.page,
      28,
    ),
    this.keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.onDrag,
    this.bottomNavigationBar,
    this.background,
    this.navBarBackgroundColor,
  });

  final String title;
  final List<Widget> children;
  final bool showBack;
  final Widget? trailing;
  final ScrollController? scrollController;
  final EdgeInsets padding;
  final ScrollViewKeyboardDismissBehavior keyboardDismissBehavior;
  final Widget? bottomNavigationBar;

  /// 铺在整页内容与导航栏下方的背景层，用于首页这类需要轻微氛围渐变的页面。
  final Widget? background;

  /// 导航栏底色；传入半透明色时会保留 Cupertino 的毛玻璃效果。
  final Color? navBarBackgroundColor;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bottomInset = bottomNavigationBar == null
        ? MediaQuery.viewPaddingOf(context).bottom
        : 0.0;

    final scrollView = CustomScrollView(
      controller: scrollController,
      // 每个 Tab 都在 IndexedStack 里常驻；不共享 PrimaryScrollController，
      // 否则切换 Tab 或直接启动某个 Tab 时会沿用别的页面的滚动位置。
      primary: false,
      keyboardDismissBehavior: keyboardDismissBehavior,
      slivers: [
        CupertinoSliverNavigationBar(
          largeTitle: Text(title),
          automaticallyImplyLeading: showBack,
          trailing: trailing,
          backgroundColor:
              navBarBackgroundColor ?? tokens.screenBg.withValues(alpha: 0.94),
          border: Border(bottom: BorderSide(color: tokens.line, width: 0.5)),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            padding.horizontal / 2,
            padding.top,
            padding.horizontal / 2,
            padding.bottom + bottomInset,
          ),
          sliver: SliverList(delegate: SliverChildListDelegate(children)),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: tokens.screenBg,
      body: background == null
          ? scrollView
          : Stack(fit: StackFit.expand, children: [background!, scrollView]),
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}
