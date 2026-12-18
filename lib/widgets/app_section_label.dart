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
      padding: padding ?? const EdgeInsets.only(top: 18, bottom: 7),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
          color: tokens.sub,
        ),
      ),
    );
  }
}
