import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'sketch/sketch_box.dart';

class WeekBars extends StatelessWidget {
  const WeekBars({
    super.key,
    required this.counts,
    required this.selectedIndex,
    this.labels = const ['一', '二', '三', '四', '五', '六', '日'],
  });

  final List<int> counts;
  final int selectedIndex;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final maxCount = counts.isEmpty
        ? 1
        : counts.fold<int>(1, (maxValue, value) => math.max(maxValue, value));

    return SizedBox(
      height: 100,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(counts.length, (index) {
          final selected = index == selectedIndex;
          final height = 8 + (counts[index] / maxCount) * 44;
          return Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  '${counts[index]}',
                  style: TextStyle(
                    fontSize: 11,
                    color: selected ? tokens.fg : tokens.sub,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: SketchBox(
                    fill: selected ? tokens.accent : tokens.grayBg,
                    stroke: selected
                        ? tokens.fg.withValues(alpha: 0.55)
                        : tokens.line,
                    strokeWidth: 1.1,
                    radius: 6,
                    seed: index + 5,
                    shadow: false,
                    doubleStroke: false,
                    child: SizedBox(height: height, width: double.infinity),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  labels[index % labels.length],
                  style: TextStyle(
                    fontSize: 11,
                    color: selected ? tokens.fg : tokens.sub,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}
