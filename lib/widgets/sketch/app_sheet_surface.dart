import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import 'paper_background.dart';

/// 手账风底部弹层：纸纹底 + 顶部墨线 + 手绘 grabber。
class AppSheetSurface extends StatelessWidget {
  const AppSheetSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 8, 18, 18),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final bodyStyle = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: PaperBackground(
        card: true,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: tokens.fg.withValues(alpha: 0.65),
                width: 1.6,
              ),
            ),
          ),
          padding: padding,
          child: Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4.5,
                    decoration: BoxDecoration(
                      color: tokens.fg.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // 弹层不在 Material/Scaffold 之下，需要自带 DefaultTextStyle，
                // 否则内联 TextStyle 会继承 MaterialApp 的黄色双下划线兜底样式。
                DefaultTextStyle(
                  style: bodyStyle.copyWith(decoration: TextDecoration.none),
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
