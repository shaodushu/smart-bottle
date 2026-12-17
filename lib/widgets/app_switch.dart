import 'package:flutter/cupertino.dart';

import '../theme/app_layout.dart';
import '../theme/app_tokens.dart';

class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.enabled = true,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  bool get _interactive => enabled && onChanged != null;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      container: true,
      enabled: _interactive,
      toggled: value,
      label: '开关',
      child: GestureDetector(
        onTap: _interactive ? () => onChanged!(!value) : null,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          height: AppSize.minTap,
          child: Center(
            child: Opacity(
              opacity: enabled ? 1 : 0.45,
              child: CupertinoSwitch(
                value: value,
                activeTrackColor: tokens.accent,
                inactiveTrackColor: tokens.grayBg,
                inactiveThumbColor: tokens.card,
                onChanged: _interactive ? (next) => onChanged!(next) : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
