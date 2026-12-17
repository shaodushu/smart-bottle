import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'sketch/sketch_box.dart';

class AppSegmented<T> extends StatelessWidget {
  const AppSegmented({
    super.key,
    required this.values,
    required this.selected,
    required this.labelBuilder,
    required this.onChanged,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelBuilder;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return SketchBox(
      fill: tokens.grayBg,
      stroke: tokens.line,
      strokeWidth: 1.2,
      radius: 12,
      seed: 21,
      shadow: false,
      doubleStroke: false,
      padding: const EdgeInsets.all(3),
      child: Row(
        children: [
          for (final value in values)
            Expanded(
              child: Semantics(
                button: true,
                inMutuallyExclusiveGroup: true,
                selected: value == selected,
                label: labelBuilder(value),
                child: GestureDetector(
                  onTap: () => onChanged(value),
                  behavior: HitTestBehavior.opaque,
                  child: value == selected
                      ? SketchBox(
                          fill: tokens.card,
                          stroke: tokens.fg.withValues(alpha: 0.62),
                          strokeWidth: 1.2,
                          radius: 9,
                          seed: 4,
                          shadow: false,
                          doubleStroke: false,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Center(
                            child: Text(
                              labelBuilder(value),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: tokens.fg,
                              ),
                            ),
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Center(
                            child: Text(
                              labelBuilder(value),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w400,
                                color: tokens.sub,
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
