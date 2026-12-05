import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'app_button.dart';
import 'app_stepper.dart';

Future<(int, int)?> showThresholdEditorSheet(
  BuildContext context, {
  required int low,
  required int high,
}) {
  return showModalBottomSheet<(int, int)>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (context) =>
        _ThresholdEditorSheet(initialLow: low, initialHigh: high),
  );
}

class _ThresholdEditorSheet extends StatefulWidget {
  const _ThresholdEditorSheet({
    required this.initialLow,
    required this.initialHigh,
  });

  final int initialLow;
  final int initialHigh;

  @override
  State<_ThresholdEditorSheet> createState() => _ThresholdEditorSheetState();
}

class _ThresholdEditorSheetState extends State<_ThresholdEditorSheet> {
  late int _low = widget.initialLow;
  late int _high = widget.initialHigh;

  bool get _valid => _low < _high;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      padding: EdgeInsets.fromLTRB(
        18,
        18,
        18,
        18 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: tokens.isMinimal
            ? BorderRadius.zero
            : const BorderRadius.vertical(top: Radius.circular(22)),
        border: tokens.isMinimal
            ? Border(top: BorderSide(color: tokens.line))
            : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('水质分级阈值', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('只影响之后的记录，不回改历史。', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  '低于算「好」',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              AppStepper(
                value: _low,
                min: 0,
                max: 2000,
                step: 10,
                suffix: ' ppm',
                onChanged: (value) => setState(() => _low = value),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  '高于算「差」',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              AppStepper(
                value: _high,
                min: 0,
                max: 2000,
                step: 10,
                suffix: ' ppm',
                onChanged: (value) => setState(() => _high = value),
              ),
            ],
          ),
          if (!_valid) ...[
            const SizedBox(height: 10),
            Text('上限必须大于下限', style: TextStyle(fontSize: 12, color: tokens.bad)),
          ],
          const SizedBox(height: 22),
          AppButton(
            label: '保存',
            expand: true,
            onPressed: _valid
                ? () => Navigator.of(context).pop((_low, _high))
                : null,
          ),
        ],
      ),
    );
  }
}
