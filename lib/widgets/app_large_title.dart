import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// iOS 式大标题页头：32pt 粗体 + 可选副标题与右侧操作。
class AppLargeTitle extends StatelessWidget {
  const AppLargeTitle(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(18, 8, 18, 10),
  });

  final String title;
  final Widget? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                    height: 1.15,
                    color: tokens.fg,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 5),
                  subtitle!,
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: trailing!,
            ),
          ],
        ],
      ),
    );
  }
}
