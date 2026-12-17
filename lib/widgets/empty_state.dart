import 'package:flutter/material.dart';

import 'mascot_view.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.body,
    this.hint,
    this.mood = MascotMood.sleepy,
  });

  final String title;
  final String body;
  final String? hint;
  final MascotMood mood;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        MascotView(size: 64, mood: mood),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          body,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (hint != null) ...[
          const SizedBox(height: 4),
          Text(
            hint!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}
