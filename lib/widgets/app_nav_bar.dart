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
      height: 48,
      child: Row(
        children: [
          if (showBack)
            GestureDetector(
              onTap: onBack ?? () => Navigator.of(context).maybePop(),
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(
                  children: [
                    Icon(Icons.arrow_back_ios_new, size: 13, color: tokens.sub),
                    const SizedBox(width: 4),
                    Text(
                      '返回',
                      style: TextStyle(
                        fontSize: 13,
                        color: tokens.sub,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            const SizedBox(width: 18),
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ...actions,
          const SizedBox(width: 18),
        ],
      ),
    );
  }
}
