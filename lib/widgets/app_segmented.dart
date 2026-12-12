import 'package:flutter/material.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';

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
    if (tokens.isMinimal) {
      return Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: tokens.line)),
        ),
        child: Row(
          children: [
            for (final value in values)
              GestureDetector(
                onTap: () => onChanged(value),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(right: 22),
                  child: Container(
                    padding: const EdgeInsets.only(bottom: 9),
                    decoration: BoxDecoration(
                      border: value == selected
                          ? Border(
                              bottom: BorderSide(color: tokens.fg, width: 2),
                            )
                          : null,
                    ),
                    child: Text(
                      labelBuilder(value),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: value == selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: value == selected ? tokens.fg : tokens.sub,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.grayBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final value in values)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(value),
                behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: AppMotion.control,
                    curve: AppMotion.out,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: value == selected ? tokens.card : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: value == selected
                        ? const [
                            BoxShadow(
                              color: Color(0x0F1C305A),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Center(
                    child: Text(
                      labelBuilder(value),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: value == selected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: value == selected ? tokens.fg : tokens.sub,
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
