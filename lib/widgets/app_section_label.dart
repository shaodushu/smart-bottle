import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

class AppSectionLabel extends StatelessWidget {
  const AppSectionLabel(this.text, {super.key, this.padding});

  final String text;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: padding ?? const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: tokens.isMinimal ? 11 : 13,
          fontWeight: tokens.isMinimal ? FontWeight.w400 : FontWeight.w500,
          letterSpacing: tokens.isMinimal ? 1.4 : 0.1,
          color: tokens.sub,
        ),
      ),
    );
  }
}
