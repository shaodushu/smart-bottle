import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import 'rough.dart';

/// 手绘纸盒表面：纸色填充 + 墨线描边 + 右下偏移阴影 + 可选按压反馈。
class SketchBox extends StatelessWidget {
  const SketchBox({
    super.key,
    required this.child,
    this.fill,
    this.stroke,
    this.strokeWidth,
    this.radius,
    this.seed = 7,
    this.shadow = true,
    this.doubleStroke = false,
    this.padding,
    this.onTap,
    this.pressScale = 0.98,
    this.shadowAlpha,
    this.shadowOffset,
    this.strokeAlpha,
  });

  final Widget child;
  final Color? fill;
  final Color? stroke;
  final double? strokeWidth;
  final double? radius;
  final int seed;
  final bool shadow;
  final bool doubleStroke;
  final EdgeInsetsGeometry? padding;
  final double? shadowAlpha;
  final Offset? shadowOffset;

  /// 描边不透明度：小控件（按钮/分段/开关）用半透明墨线，底下的纸纹能透出来，
  /// 不会像一圈实黑胶带那样生硬。
  final double? strokeAlpha;
  final VoidCallback? onTap;
  final double pressScale;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    Widget content = CustomPaint(
      painter: SketchBoxPainter(
        fill: fill ?? tokens.card,
        stroke: stroke ?? tokens.fg,
        strokeWidth: strokeWidth ?? tokens.stroke,
        strokeAlpha: strokeAlpha ?? 1.0,
        radius: radius ?? tokens.radius,
        seed: seed,
        shadow: shadow,
        doubleStroke: doubleStroke,
        shadowAlpha: shadowAlpha ?? tokens.shadowAlpha,
        shadowOffset: shadowOffset ?? tokens.shadowOffset,
      ),
      child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
    );
    if (onTap != null) {
      content = _SketchPress(onTap: onTap!, scale: pressScale, child: content);
    }
    return content;
  }
}

/// 与 [PressScale] 行为一致；单独保留以免 sketch 目录反向依赖。
class _SketchPress extends StatefulWidget {
  const _SketchPress({
    required this.child,
    required this.onTap,
    required this.scale,
  });

  final Widget child;
  final VoidCallback onTap;
  final double scale;

  @override
  State<_SketchPress> createState() => _SketchPressState();
}

class _SketchPressState extends State<_SketchPress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => _controller.forward(),
      onTapUp: (_) => _controller.reverse(),
      onTapCancel: () => _controller.reverse(),
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final curved = Curves.easeOut.transform(_controller.value);
          final scale = reduce ? 1.0 : 1 - (1 - widget.scale) * curved;
          return Transform.scale(scale: scale, child: child);
        },
        child: widget.child,
      ),
    );
  }
}

class SketchBoxPainter extends CustomPainter {
  const SketchBoxPainter({
    required this.fill,
    required this.stroke,
    required this.strokeWidth,
    required this.radius,
    required this.seed,
    required this.shadow,
    required this.doubleStroke,
    required this.shadowAlpha,
    required this.shadowOffset,
    this.strokeAlpha = 1.0,
  });

  final Color fill;
  final Color stroke;
  final double strokeWidth;

  /// 描边透明度（1.0 = 原样使用 [stroke]）。
  final double strokeAlpha;
  final double radius;
  final int seed;
  final bool shadow;
  final bool doubleStroke;
  final double shadowAlpha;
  final Offset shadowOffset;

  @override
  void paint(Canvas canvas, Size size) {
    paintSketchBox(
      canvas,
      size,
      fill: fill,
      stroke: strokeAlpha >= 1.0
          ? stroke
          : stroke.withValues(alpha: stroke.a * strokeAlpha),
      strokeWidth: strokeWidth,
      radius: radius,
      seed: seed,
      shadow: shadow,
      doubleStroke: doubleStroke,
      shadowAlpha: shadowAlpha,
      shadowOffset: shadowOffset,
      jitter: math.min(1.0, math.max(0.55, size.shortestSide / 140)),
    );
  }

  @override
  bool shouldRepaint(covariant SketchBoxPainter oldDelegate) {
    return oldDelegate.fill != fill ||
        oldDelegate.stroke != stroke ||
        oldDelegate.strokeAlpha != strokeAlpha ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.radius != radius ||
        oldDelegate.seed != seed ||
        oldDelegate.shadow != shadow ||
        oldDelegate.doubleStroke != doubleStroke ||
        oldDelegate.shadowAlpha != shadowAlpha ||
        oldDelegate.shadowOffset != shadowOffset;
  }
}
