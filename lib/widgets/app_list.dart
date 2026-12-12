import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'app_card.dart';
import 'press_scale.dart';

class AppList extends StatelessWidget {
  const AppList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    if (tokens.isMinimal) {
      return Column(children: children);
    }
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(children: children),
    );
  }
}

class AppListRow extends StatelessWidget {
  const AppListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.isLast = false,
    this.showChevron = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool isLast;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final content = Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 10)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: tokens.isMinimal ? 14.5 : 13.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.fg,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
        if (trailing != null)
          trailing!
        else if (showChevron)
          Icon(Icons.chevron_right, size: 18, color: tokens.sub),
      ],
    );

    return PressScale(
      onTap: onTap ?? () {},
      enabled: onTap != null,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: tokens.isMinimal ? 20 : 13),
        decoration: BoxDecoration(
          border: isLast
              ? null
              : Border(
                  bottom: BorderSide(
                    color: tokens.isMinimal ? tokens.line : tokens.grayBg,
                  ),
                ),
        ),
        child: content,
      ),
    );
  }
}
