import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import '../../theme/app_type.dart';

/// 手写数字：逐位固定宽度槽位，刷新/滚动时不抖动。
class HandNumber extends StatelessWidget {
  const HandNumber(
    this.value, {
    super.key,
    required this.style,
    this.color,
    this.slotWidth = 0.56,
  });

  final String value;
  final TextStyle style;
  final Color? color;

  /// 每个数字占用的字号倍数宽度。
  final double slotWidth;

  @override
  Widget build(BuildContext context) {
    final effective = style.copyWith(
      color: color ?? style.color ?? context.tokens.fg,
      fontFamily: AppFonts.number,
      fontFeatures: const [FontFeature.tabularFigures()],
      height: 1.0,
    );
    final digitStyle = effective.copyWith(letterSpacing: 0);
    final cells = <Widget>[];
    for (final ch in value.split('')) {
      if (_isDigit(ch)) {
        cells.add(
          SizedBox(
            width: effective.fontSize! * slotWidth,
            child: Text(
              ch,
              textAlign: TextAlign.center,
              style: digitStyle,
              maxLines: 1,
              softWrap: false,
            ),
          ),
        );
      } else {
        cells.add(
          Text(
            ch,
            style: effective.copyWith(fontFamily: AppFonts.hand, height: 1.25),
            maxLines: 1,
            softWrap: false,
          ),
        );
      }
    }
    return Semantics(
      label: value,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: cells,
        ),
      ),
    );
  }

  static bool _isDigit(String ch) {
    final code = ch.codeUnitAt(0);
    return code >= 48 && code <= 57;
  }
}
