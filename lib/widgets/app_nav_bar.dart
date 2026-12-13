import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

class AppNavBar extends StatelessWidget {
  const AppNavBar({
    super.key,
    required this.title,
    this.showBack = true,
    this.actions = const [],
    this.onBack,
  });

  final String title;
  final bool showBack;
  final List<Widget> actions;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          if (showBack)
            GestureDetector(
              onTap: onBack ?? () => Navigator.of(context).maybePop(),
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Icon(
                  Icons.arrow_back_ios_new,
                  size: 17,
                  color: tokens.accent,
                ),
              ),
            )
          else
            const SizedBox(width: 12),
          Expanded(
            child: Center(
              child: title.isEmpty
                  ? const SizedBox.shrink()
                  : Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: tokens.fg,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
          ),
          ...actions,
          const SizedBox(width: 16),
        ],
      ),
    );
  }
}
