import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

/// 确定性伪随机：同一 seed 每次生成同样的抖动，滚动/重建不闪动。
class SketchRand {
  SketchRand(int seed) : _state = ((seed * 2654435761) & 0x7fffffff) | 1;

  int _state;

  double next() {
    _state = (_state * 1103515245 + 12345) & 0x7fffffff;
    return _state / 0x7fffffff;
  }

  double range(double min, double max) => min + (max - min) * next();
}

void _roughLine(Path path, Offset a, Offset b, SketchRand rand, double amp) {
  final delta = b - a;
  final length = delta.distance;
  if (length < 0.5) return;
  final normal = Offset(-delta.dy / length, delta.dx / length);
  final segments = math.max(1, (length / 26).round());
  var prev = a;
  for (var i = 1; i <= segments; i++) {
    final t = i / segments;
    final base = Offset.lerp(a, b, t)!;
    final jitter = i == segments ? 0.0 : rand.range(-amp, amp);
    final end = base + normal * jitter;
    final ctrl =
        Offset.lerp(prev, end, 0.5)! +
        normal * rand.range(-amp * 0.7, amp * 0.7);
    path.quadraticBezierTo(ctrl.dx, ctrl.dy, end.dx, end.dy);
    prev = end;
  }
}

void _corner(
  Path path,
  Offset cornerPoint,
  Offset to,
  SketchRand rand,
  double amp,
) {
  final ctrl =
      cornerPoint + Offset(rand.range(-amp, amp), rand.range(-amp, amp));
  path.quadraticBezierTo(ctrl.dx, ctrl.dy, to.dx, to.dy);
}

/// 手绘圆角矩形：四边轻微起伏、四角圆弧，闭合路径。
Path roughRoundedRectPath(
  Rect rect,
  double radius,
  int seed, {
  double amp = 1.0,
}) {
  final rand = SketchRand(seed);
  final r = math.min(radius, math.min(rect.width, rect.height) / 2);
  final l = rect.left;
  final t = rect.top;
  final rg = rect.right;
  final b = rect.bottom;
  final path = Path()..moveTo(l, t + r);
  _corner(path, Offset(l, t), Offset(l + r, t), rand, amp);
  _roughLine(path, Offset(l + r, t), Offset(rg - r, t), rand, amp);
  _corner(path, Offset(rg, t), Offset(rg, t + r), rand, amp);
  _roughLine(path, Offset(rg, t + r), Offset(rg, b - r), rand, amp);
  _corner(path, Offset(rg, b), Offset(rg - r, b), rand, amp);
  _roughLine(path, Offset(rg - r, b), Offset(l + r, b), rand, amp);
  _corner(path, Offset(l, b), Offset(l, b - r), rand, amp);
  _roughLine(path, Offset(l, b - r), Offset(l, t + r), rand, amp);
  path.close();
  return path;
}

/// 水平/斜向波浪线，用于分隔线。
Path wavyLinePath(
  Offset start,
  Offset end, {
  double amplitude = 1.1,
  double wavelength = 14,
  int seed = 1,
}) {
  final rand = SketchRand(seed);
  final delta = end - start;
  final length = delta.distance;
  if (length < 0.5) return Path();
  final dir = delta / length;
  final normal = Offset(-dir.dy, dir.dx);
  final count = math.max(2, (length / (wavelength / 2)).ceil());
  final path = Path()..moveTo(start.dx, start.dy);
  final phase = rand.range(-0.3, 0.3);
  for (var i = 1; i <= count; i++) {
    final t = i / count;
    final along = start + dir * (length * t);
    final wave = math.sin(t * count * math.pi * 0.5 + phase) * amplitude;
    final pt = along + normal * wave;
    path.lineTo(pt.dx, pt.dy);
  }
  return path;
}

/// 用一支笔触画一个手绘盒子：填充纸色 + 墨线描边 + 右下偏移阴影。
void paintSketchBox(
  Canvas canvas,
  Size size, {
  required Color fill,
  required Color stroke,
  required double strokeWidth,
  required double radius,
  int seed = 7,
  bool shadow = true,
  Color? shadowColor,
  Offset shadowOffset = const Offset(1.8, 1.8),
  double shadowAlpha = 0.11,
  bool doubleStroke = false,
  double jitter = 1.0,
}) {
  final pad = strokeWidth / 2 + 0.6;
  final room = shadow ? shadowOffset : Offset.zero;
  final rect = Rect.fromLTWH(
    pad,
    pad,
    math.max(0, size.width - pad * 2 - room.dx),
    math.max(0, size.height - pad * 2 - room.dy),
  );
  if (rect.width <= 0 || rect.height <= 0) return;
  // 抖动幅度收敛到最大值 0.62，保持“手画”但不显得粗糙。
  final amp = jitter * 0.55;

  if (shadow) {
    final shadowPath = roughRoundedRectPath(
      rect.shift(shadowOffset),
      radius,
      seed + 3,
      amp: amp,
    );
    canvas.drawPath(
      shadowPath,
      Paint()..color = (shadowColor ?? stroke).withValues(alpha: shadowAlpha),
    );
  }

  final fillPath = roughRoundedRectPath(rect, radius, seed, amp: amp);
  canvas.drawPath(fillPath, Paint()..color = fill);

  final strokePaint = Paint()
    ..color = stroke
    ..style = PaintingStyle.stroke
    ..strokeWidth = strokeWidth
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  canvas.drawPath(fillPath, strokePaint);

  if (doubleStroke) {
    final echo = roughRoundedRectPath(
      rect.deflate(0.4),
      math.max(0, radius - 0.4),
      seed + 17,
      amp: amp * 1.15,
    );
    canvas.drawPath(
      echo,
      Paint()
        ..color = stroke.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 0.55
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }
}
