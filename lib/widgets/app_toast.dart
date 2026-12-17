import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';
import 'app_icon.dart';
import 'sketch/sketch_box.dart';

enum AppToastTone { info, success, warning, error }

void showAppToast(
  BuildContext context,
  String message, {
  AppToastTone tone = AppToastTone.info,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  late OverlayEntry entry;
  var removed = false;

  void remove() {
    if (removed) return;
    removed = true;
    if (entry.mounted) entry.remove();
  }

  entry = OverlayEntry(
    builder: (context) =>
        _AppToastBubble(message: message, tone: tone, onDismiss: remove),
  );
  overlay.insert(entry);
}

class _AppToastBubble extends StatefulWidget {
  const _AppToastBubble({
    required this.message,
    required this.tone,
    required this.onDismiss,
  });

  final String message;
  final AppToastTone tone;
  final VoidCallback onDismiss;

  @override
  State<_AppToastBubble> createState() => _AppToastBubbleState();
}

class _AppToastBubbleState extends State<_AppToastBubble> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 2200), widget.onDismiss);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final (icon, color) = switch (widget.tone) {
      AppToastTone.success => (AppIcons.checkCircle, tokens.good),
      AppToastTone.warning => (AppIcons.warnTriangle, tokens.warn),
      AppToastTone.error => (AppIcons.octagonX, tokens.bad),
      AppToastTone.info => (AppIcons.infoCircle, tokens.accent),
    };
    final bottom = MediaQuery.viewPaddingOf(context).bottom + 76;

    return Positioned(
      left: 24,
      right: 24,
      bottom: bottom,
      child: IgnorePointer(
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: AppMotion.control,
            curve: AppMotion.out,
            builder: (context, value, child) => Opacity(
              opacity: value,
              child: Transform.translate(
                offset: Offset(0, 12 * (1 - value)),
                child: child,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              child: SketchBox(
                fill: tokens.card,
                stroke: tokens.fg.withValues(alpha: 0.8),
                strokeWidth: 1.6,
                radius: 12,
                seed: 19,
                shadow: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(icon, size: 18, color: color),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        widget.message,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                          color: tokens.fg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
