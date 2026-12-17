import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_layout.dart';
import '../theme/app_tokens.dart';
import 'sketch/paper_background.dart';
import 'sketch/wavy_divider.dart';

/// 手账页面骨架：纸张底 + Cupertino 大标题折叠导航栏 + 波浪分隔线 + sliver 内容。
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
      AppSpace.sm,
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

  /// 叠在纸张底上的氛围层（可选）。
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
          border: Border(
            bottom: BorderSide(
              color: tokens.line.withValues(alpha: 0.55),
              width: 0.8,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: padding.horizontal / 2),
            child: WavyDivider(
              color: tokens.line,
              seed: (title.length % 7) + 2,
            ),
          ),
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
      body: PaperBackground(
        child: Stack(fit: StackFit.expand, children: [?background, scrollView]),
      ),
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}
