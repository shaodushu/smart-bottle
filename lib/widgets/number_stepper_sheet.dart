import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'app_button.dart';
import 'app_stepper.dart';

Future<int?> showNumberStepperSheet(
  BuildContext context, {
  required String title,
  required int value,
  required int min,
  required int max,
  int step = 1,
  String suffix = '',
  String? caption,
}) {
  return showCupertinoModalPopup<int>(
    context: context,
    builder: (context) => _NumberStepperSheet(
      title: title,
      initialValue: value,
      min: min,
      max: max,
      step: step,
      suffix: suffix,
      caption: caption,
    ),
  );
}

class _NumberStepperSheet extends StatefulWidget {
  const _NumberStepperSheet({
    required this.title,
    required this.initialValue,
    required this.min,
    required this.max,
    required this.step,
    required this.suffix,
    this.caption,
  });

  final String title;
  final int initialValue;
  final int min;
  final int max;
  final int step;
  final String suffix;
  final String? caption;

  @override
  State<_NumberStepperSheet> createState() => _NumberStepperSheetState();
}

class _NumberStepperSheetState extends State<_NumberStepperSheet> {
  late int _value = widget.initialValue;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        18,
        18,
        18,
        18 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: tokens.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
          if (widget.caption != null) ...[
            const SizedBox(height: 4),
            Text(widget.caption!, style: Theme.of(context).textTheme.bodySmall),
          ],
          const SizedBox(height: 20),
          Center(
            child: AppStepper(
              value: _value,
              min: widget.min,
              max: widget.max,
              step: widget.step,
              suffix: widget.suffix,
              onChanged: (value) => setState(() => _value = value),
            ),
          ),
          const SizedBox(height: 24),
          AppButton(
            label: '完成',
            expand: true,
            onPressed: () => Navigator.of(context).pop(_value),
          ),
        ],
      ),
    );
  }
}
