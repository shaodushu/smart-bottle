import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 按下即给缩放 + 触感反馈；可打断，从当前值重定向。
///
/// 因持有 [AnimationController] 必须是 StatefulWidget——本项目其他 widget
/// 多为无状态，这是压按反馈需要的例外。
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    required this.onTap,
    this.enabled = true,
    this.scale = 0.97,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );
  late Animation<double> _scale = _drive();

  Animation<double> _drive() => CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOut,
      ).drive(Tween<double>(begin: 1, end: widget.scale));

  @override
  void didUpdateWidget(covariant PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scale != widget.scale) {
      setState(() => _scale = _drive());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _down(TapDownDetails _) {
    if (!widget.enabled) return;
    HapticFeedback.selectionClick();
    _controller.forward();
  }

  void _up(TapUpDetails _) => _controller.reverse();
  void _cancel() => _controller.reverse();

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      onTap: widget.enabled ? widget.onTap : null,
      onTapDown: widget.enabled ? _down : null,
      onTapUp: widget.enabled ? _up : null,
      onTapCancel: widget.enabled ? _cancel : null,
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => Transform.scale(
          scale: reduce ? 1 : _scale.value,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}
