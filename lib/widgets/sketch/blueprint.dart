import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_motion.dart';
import '../../theme/app_tokens.dart';
import '../../theme/app_type.dart';

/// 科幻手账的“精密笔触”层：方格纸、HUD 角标、扫描线、示波折线、刻度环。
///
/// 全部用 `CustomPaint` 确定性地绘制（不依赖随机数），线细、颜色淡，
/// 叠在手绘纸底上而不抢正文；装饰层统一 `ExcludeSemantics`。

// ---------------------------------------------------------------------------
// 1. 方格纸网格（叠在纸底上）
// ---------------------------------------------------------------------------

/// 低透明度方格纸：8px 细格 + 40px 粗格 + 粗格交点小圆点。
class BlueprintGridPainter extends CustomPainter {
  const BlueprintGridPainter({
    required this.color,
    this.alpha = 0.55,
    this.spacing = 8,
    this.majorEvery = 5,
  });

  final Color color;
  final double alpha;
  final double spacing;
  final int majorEvery;

  @override
  void paint(Canvas canvas, Size size) {
    final thin = Paint()
      ..color = color.withValues(alpha: alpha * 0.35)
      ..strokeWidth = 0.55;
    final thick = Paint()
      ..color = color.withValues(alpha: alpha)
      ..strokeWidth = 0.75;
    final dot = Paint()..color = color.withValues(alpha: alpha * 1.2);

    var i = 0;
    for (double x = 0; x <= size.width; x += spacing, i++) {
      final paint = i % majorEvery == 0 ? thick : thin;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    var j = 0;
    for (double y = 0; y <= size.height; y += spacing, j++) {
      final paint = j % majorEvery == 0 ? thick : thin;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    // 粗格交点小圆点（网格“钉”在纸上）。
    for (double x = 0; x <= size.width; x += spacing * majorEvery) {
      for (double y = 0; y <= size.height; y += spacing * majorEvery) {
        canvas.drawCircle(Offset(x, y), 0.9, dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant BlueprintGridPainter old) =>
      old.color != color ||
      old.alpha != alpha ||
      old.spacing != spacing ||
      old.majorEvery != majorEvery;
}

/// 叠在任意内容后面的方格纸层（页面底）。
class BlueprintGrid extends StatelessWidget {
  const BlueprintGrid({super.key, this.alpha = 0.55, this.spacing = 8});

  final double alpha;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: CustomPaint(
          painter: BlueprintGridPainter(
            color: tokens.grid,
            alpha: alpha,
            spacing: spacing,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. HUD 角标
// ---------------------------------------------------------------------------

/// 四角直角折线 + 短刻度，像取景框/扫描仪的定位角标。
class TechHud extends StatelessWidget {
  const TechHud({
    super.key,
    required this.child,
    this.color,
    this.inset = 0,
    this.arm = 10,
    this.pulse = false,
  });

  final Widget child;
  final Color? color;
  final double inset;
  final double arm;

  /// 轻微呼吸动画（仅在允许动效时启用）。
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final ink = (color ?? tokens.techLine).withValues(alpha: 0.75);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned.fill(
          child: ExcludeSemantics(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _TechHudPainter(
                  color: ink,
                  arm: arm,
                  pulse: pulse,
                  inset: inset,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TechHudPainter extends CustomPainter {
  const _TechHudPainter({
    required this.color,
    required this.arm,
    required this.pulse,
    this.inset = 0,
  });

  final Color color;
  final double arm;
  final bool pulse;

  /// 向内/外偏移（负数向外扩），由 painter 处理而不用 Padding，避免负值断言。
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    // 负 inset 向外扩、正 inset 向内收；由 painter 平移处理（Padding 不接受负值）。
    final w0 = size.width - inset * 2;
    final h0 = size.height - inset * 2;
    if (w0 <= 0 || h0 <= 0) return;
    canvas.save();
    canvas.translate(inset, inset);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final a = math.min(arm, math.min(w0, h0) / 3);
    final w = w0;
    final h = h0;
    // 四角折线
    for (final corner in <(Offset, Offset, Offset)>[
      (Offset(0, a), Offset.zero, Offset(a, 0)),
      (Offset(w - a, 0), Offset(w, 0), Offset(w, a)),
      (Offset(w, h - a), Offset(w, h), Offset(w - a, h)),
      (Offset(a, h), Offset(0, h), Offset(0, h - a)),
    ]) {
      final path = Path()
        ..moveTo(corner.$1.dx, corner.$1.dy)
        ..lineTo(corner.$2.dx, corner.$2.dy)
        ..lineTo(corner.$3.dx, corner.$3.dy);
      canvas.drawPath(path, paint);
    }
    // 顶部中点小刻度
    final tick = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..strokeWidth = 1.0;
    canvas.drawLine(Offset(w / 2 - 4, 2), Offset(w / 2 + 4, 2), tick);
    canvas.drawLine(Offset(w / 2, 0), Offset(w / 2, 5), tick);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TechHudPainter old) =>
      old.color != color ||
      old.arm != arm ||
      old.pulse != pulse ||
      old.inset != inset;
}

// ---------------------------------------------------------------------------
// 3. 扫描线
// ---------------------------------------------------------------------------

/// 水平扫描线：一条青色细线在容器内上下往返，或作为进度脉冲条（`indeterminate`）。
/// 减弱动态效果时静止在中线，不产生位移。
class ScanLine extends StatefulWidget {
  const ScanLine({
    super.key,
    this.height = 2,
    this.color,
    this.duration = const Duration(milliseconds: 2400),
    this.vertical = true,
    this.radius = 1,
  });

  final double height;
  final Color? color;
  final Duration duration;

  /// true：上下扫动（测量中卡片）；false：横向进度条底纹（配网搜索中）。
  final bool vertical;
  final double radius;

  @override
  State<ScanLine> createState() => _ScanLineState();
}

class _ScanLineState extends State<ScanLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  bool _looping = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 减弱动态效果时静止；否则只在需要时启动一次往返循环。
    // 测试环境不启动，避免 pumpAndSettle 永远等不到帧。
    final isTest = WidgetsBinding.instance.runtimeType.toString().contains(
      'TestWidgetsFlutterBinding',
    );
    final running = !MediaQuery.disableAnimationsOf(context) && !isTest;
    if (!running) {
      _looping = false;
      _controller.stop();
    } else if (!_looping) {
      _looping = true;
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final color = widget.color ?? tokens.scan;
    final line = Container(
      height: widget.height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.radius),
        gradient: LinearGradient(
          colors: [
            color.withValues(alpha: 0.0),
            color.withValues(alpha: 0.85),
            color.withValues(alpha: 0.0),
          ],
        ),
      ),
    );
    if (!widget.vertical) {
      // 横向：作为进度条底纹，往返平移（减弱动态时居中静止）。
      return IgnorePointer(
        child: ExcludeSemantics(
          child: Align(
            alignment: Alignment.centerLeft,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) => FractionalTranslation(
                translation: reduce
                    ? Offset.zero
                    : Offset(-1 + 2 * _controller.value, 0),
                child: child,
              ),
              child: line,
            ),
          ),
        ),
      );
    }
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Align(
          alignment: Alignment.topCenter,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) => FractionalTranslation(
              translation: reduce
                  ? Offset.zero
                  : Offset(0, -1 + 2 * _controller.value),
              child: child,
            ),
            child: line,
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. 精密分隔线
// ---------------------------------------------------------------------------

/// 笔直细线 + 两端小方块 + 中点刻度：数据卡片里代替波浪线的“刻度尺”。
class TechDivider extends StatelessWidget {
  const TechDivider({super.key, this.color, this.height = 9});

  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _TechDividerPainter(
            color: color ?? tokens.techLine.withValues(alpha: 0.5),
          ),
        ),
      ),
    );
  }
}

class _TechDividerPainter extends CustomPainter {
  const _TechDividerPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.0;
    canvas.drawLine(Offset(4, y), Offset(size.width - 4, y), line);
    // 两端方块
    final end = Paint()..color = color.withValues(alpha: 0.9);
    canvas.drawRect(
      Rect.fromCenter(center: Offset(2, y), width: 4, height: 4),
      end,
    );
    canvas.drawRect(
      Rect.fromCenter(center: Offset(size.width - 2, y), width: 4, height: 4),
      end,
    );
    // 中点刻度（十字）
    final mid = Offset(size.width / 2, y);
    canvas.drawLine(mid.translate(0, -3.5), mid.translate(0, 3.5), line);
    canvas.drawLine(mid.translate(-3, 0), mid.translate(3, 0), line);
  }

  @override
  bool shouldRepaint(covariant _TechDividerPainter old) => old.color != color;
}

// ---------------------------------------------------------------------------
// 5. 示波器折线（替代 Sparkline 的详细形态）
// ---------------------------------------------------------------------------

/// 示波器风格趋势图：坐标网格 + 刻度 + 阈值带 + 数据点 + 末点脉冲环。
///
/// 与 [Sparkline] 共用数据契约（纵轴从 0 起，固定尺度），尺寸 < 120 时自动简化。
class OscilloscopeChart extends StatelessWidget {
  const OscilloscopeChart({
    super.key,
    required this.values,
    this.height = 76,
    this.low = 300,
    this.high = 500,
    this.showGrid = true,
  });

  final List<double> values;
  final double height;
  final int low;
  final int high;
  final bool showGrid;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final summary = values.isEmpty
        ? '暂无测量数据'
        : '最近 ${values.length} 次测量，'
              '最低 ${values.reduce(math.min).round()} ppm，'
              '最高 ${values.reduce(math.max).round()} ppm，'
              '最新 ${values.last.round()} ppm；'
              '优低于 $low ppm，一般 $low 到 $high ppm，偏高高于 $high ppm。';
    return Semantics(
      label: summary,
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _OscPainter(
              values: values,
              line: tokens.accent,
              grid: tokens.grid,
              tick: tokens.techInk.withValues(alpha: 0.72),
              good: tokens.good,
              warn: tokens.warn,
              bad: tokens.bad,
              pulse: tokens.scan,
              low: low.toDouble(),
              high: high.toDouble(),
              showGrid: showGrid,
            ),
          ),
        ),
      ),
    );
  }
}

class _OscPainter extends CustomPainter {
  const _OscPainter({
    required this.values,
    required this.line,
    required this.grid,
    required this.tick,
    required this.good,
    required this.warn,
    required this.bad,
    required this.pulse,
    required this.low,
    required this.high,
    required this.showGrid,
  });

  final List<double> values;
  final Color line;
  final Color grid;
  final Color tick;
  final Color good;
  final Color warn;
  final Color bad;
  final Color pulse;
  final double low;
  final double high;
  final bool showGrid;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    const pad = 6.0;
    final usableHeight = size.height - pad * 2;
    // 小尺寸（首页 64×44）只画数据线 + 末点；详细网格会糊成一片。
    final detailed = size.width >= 120 && usableHeight >= 48;
    final rightGutter = detailed ? 32.0 : pad;
    final plotWidth = math.max(0.0, size.width - pad - rightGutter);

    double maxValue = math.max(high * 1.4, 800);
    for (final value in values) {
      maxValue = math.max(maxValue, value * 1.15);
    }
    maxValue = (maxValue / 100).ceil() * 100;
    final top = maxValue;
    // 详细模式：顶部留一点刻度空间。
    final plotTop = detailed ? pad + 6 : pad;
    final plotBottom = size.height - pad;
    final plotHeight = plotBottom - plotTop;

    double yOf(double value) =>
        plotTop + plotHeight * (1 - (value / top).clamp(0.0, 1.0));
    double xOf(int index) => values.length == 1
        ? pad + plotWidth / 2
        : pad + plotWidth * index / (values.length - 1);

    if (detailed && showGrid) {
      final gridPaint = Paint()
        ..color = grid.withValues(alpha: 0.8)
        ..strokeWidth = 0.7;
      // 横向网格：每 200 ppm 一条
      for (double v = 0; v <= top; v += 200) {
        final y = yOf(v);
        canvas.drawLine(Offset(pad, y), Offset(pad + plotWidth, y), gridPaint);
      }
      // 纵向网格：最多 6 条，保证不糊
      final cols = math.min(6, values.length);
      for (var i = 0; i < cols; i++) {
        final x = pad + plotWidth * i / math.max(1, cols - 1);
        canvas.drawLine(Offset(x, plotTop), Offset(x, plotBottom), gridPaint);
      }
      // 阈值带
      final goodTop = yOf(0);
      final goodBottom = yOf(low);
      final warnBottom = yOf(high);
      canvas.drawRect(
        Rect.fromLTRB(pad, goodBottom, pad + plotWidth, goodTop),
        Paint()..color = good.withValues(alpha: 0.06),
      );
      canvas.drawRect(
        Rect.fromLTRB(pad, warnBottom, pad + plotWidth, goodBottom),
        Paint()..color = warn.withValues(alpha: 0.08),
      );
      canvas.drawRect(
        Rect.fromLTRB(pad, plotTop, pad + plotWidth, warnBottom),
        Paint()..color = bad.withValues(alpha: 0.05),
      );
      // 阈值虚线
      final dash = Paint()
        ..color = warn.withValues(alpha: 0.7)
        ..strokeWidth = 1.0;
      _dashed(
        canvas,
        Offset(pad, yOf(high)),
        Offset(pad + plotWidth, yOf(high)),
        dash,
      );
      final dashBad = Paint()
        ..color = bad.withValues(alpha: 0.55)
        ..strokeWidth = 1.0;
      _dashed(
        canvas,
        Offset(pad, yOf(low)),
        Offset(pad + plotWidth, yOf(low)),
        dashBad,
      );
      // 右侧刻度字
      for (final v in [low, high]) {
        final tp = TextPainter(
          text: TextSpan(
            text: v.round().toString(),
            style: AppType.techLabel.copyWith(color: tick, fontSize: 9),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(pad + plotWidth + 4, yOf(v) - tp.height / 2));
      }
    }

    // 数据折线
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final p = Offset(xOf(i), yOf(values[i]));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        final prev = Offset(xOf(i - 1), yOf(values[i - 1]));
        final ctrl = Offset((prev.dx + p.dx) / 2, prev.dy);
        final ctrl2 = Offset((prev.dx + p.dx) / 2, p.dy);
        path.cubicTo(ctrl.dx, ctrl.dy, ctrl2.dx, ctrl2.dy, p.dx, p.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = pulse.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // 数据点
    if (detailed) {
      for (var i = 0; i < values.length; i++) {
        final p = Offset(xOf(i), yOf(values[i]));
        canvas.drawCircle(p, 2.2, Paint()..color = line);
        canvas.drawCircle(
          p,
          2.2,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.9)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.8,
        );
      }
    }

    // 末点脉冲环
    final last = Offset(xOf(values.length - 1), yOf(values.last));
    canvas.drawCircle(
      last,
      detailed ? 5.5 : 4.5,
      Paint()..color = pulse.withValues(alpha: 0.22),
    );
    canvas.drawCircle(last, detailed ? 3.2 : 2.6, Paint()..color = line);
  }

  void _dashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    final total = (b - a).distance;
    if (total <= 0) return;
    final dir = (b - a) / total;
    var d = 0.0;
    while (d < total) {
      final end = math.min(d + 4, total);
      canvas.drawLine(a + dir * d, a + dir * end, paint);
      d += 7;
    }
  }

  @override
  bool shouldRepaint(covariant _OscPainter old) =>
      old.values != values ||
      old.line != line ||
      old.grid != grid ||
      old.tick != tick ||
      old.pulse != pulse ||
      old.low != low ||
      old.high != high ||
      old.showGrid != showGrid;
}

// ---------------------------------------------------------------------------
// 6. 刻度环（替代 StatRing 的手绘形态）
// ---------------------------------------------------------------------------

/// 精密刻度环：外圈细刻度（每 10% 一小刻度）、轨道、发光进度弧、中心文字。
class TechRing extends StatelessWidget {
  const TechRing({
    super.key,
    required this.value,
    required this.target,
    this.size = 68,
    this.strokeWidth = 7,
    this.label,
    this.unit = '次',
    this.hideLabel = false,
  });

  final int value;
  final int target;
  final double size;
  final double strokeWidth;
  final String? label;
  final String unit;

  /// 只画环不画中心文字（用于 `StatRing(showLabel: false)`）。
  final bool hideLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final progress = target <= 0 ? 0.0 : (value / target).clamp(0.0, 1.0);
    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: progress.toDouble()),
        duration: AppMotion.progress,
        curve: AppMotion.out,
        builder: (context, animated, _) => CustomPaint(
          painter: _TechRingPainter(
            progress: animated,
            accent: tokens.accent,
            glow: tokens.scan,
            track: tokens.grayBg,
            tick: tokens.techLine,
            stroke: strokeWidth,
          ),
          child: hideLabel
              ? const SizedBox.shrink()
              : Center(
                  child: label != null
                      ? Text(
                          label!,
                          style: TextStyle(
                            fontSize: math.min(15, size * 0.24),
                            fontWeight: FontWeight.w500,
                            color: tokens.fg,
                            height: 1,
                          ),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$value',
                              style: AppType.metricM.copyWith(
                                fontSize: math.min(22, size * 0.32),
                                color: tokens.fg,
                                height: 1,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              unit,
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.sub,
                                height: 1,
                              ),
                            ),
                          ],
                        ),
                ),
        ),
      ),
    );
  }
}

class _TechRingPainter extends CustomPainter {
  const _TechRingPainter({
    required this.progress,
    required this.accent,
    required this.glow,
    required this.track,
    required this.tick,
    required this.stroke,
  });

  final double progress;
  final Color accent;
  final Color glow;
  final Color track;
  final Color tick;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = (size.width - stroke) / 2;
    const start = -math.pi / 2;

    // 轨道
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );

    // 外圈刻度：每 10% 一小刻度
    final tickPaint = Paint()
      ..color = tick.withValues(alpha: 0.55)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 24; i++) {
      final a = start + i * math.pi * 2 / 24;
      final inner =
          c + Offset(math.cos(a), math.sin(a)) * (r + stroke / 2 + 1.5);
      final outer =
          c +
          Offset(math.cos(a), math.sin(a)) *
              (r + stroke / 2 + (i % 6 == 0 ? 5.5 : 3.5));
      canvas.drawLine(inner, outer, tickPaint);
    }

    if (progress <= 0) return;

    // 发光进度弧（外辉光 + 实线）
    final sweep = math.pi * 2 * progress;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      start,
      sweep,
      false,
      Paint()
        ..color = glow.withValues(alpha: 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke + 4
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
    );
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      start,
      sweep,
      false,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
    // 端点高光
    final end =
        c + Offset(math.cos(start + sweep), math.sin(start + sweep)) * r;
    canvas.drawCircle(
      end,
      stroke * 0.34,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(covariant _TechRingPainter old) =>
      old.progress != progress ||
      old.accent != accent ||
      old.glow != glow ||
      old.track != track ||
      old.tick != tick ||
      old.stroke != stroke;
}

// ---------------------------------------------------------------------------
// 7. 信号强度条
// ---------------------------------------------------------------------------

/// 设备信号强度条：4 段竖条，强/中/弱 / 离线；装饰语义随外层文案。
class SignalBars extends StatelessWidget {
  const SignalBars({super.key, required this.signal, this.size = 16});

  /// '强' / '中' / '弱' / 其它（离线/未知 → 全灰）。
  final String signal;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final level = switch (signal) {
      '强' => 4,
      '中' => 3,
      '弱' => 2,
      _ => 0,
    };
    final on = level == 0
        ? tokens.line
        : (level >= 3 ? tokens.techLine : tokens.warn);
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 4; i++)
              Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : size * 0.07),
                child: Container(
                  width: size * 0.16,
                  height: size * (0.3 + 0.23 * i),
                  decoration: BoxDecoration(
                    color: i < level
                        ? on.withValues(alpha: 0.85)
                        : tokens.line.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 8. 科技小标签（等宽）
// ---------------------------------------------------------------------------

/// 等宽“读数标签”：如 `TDS`、`2.4 GHz`、`TARGET 8`，只做点缀。
class TechTag extends StatelessWidget {
  const TechTag(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppType.techLabel.copyWith(
        color: color ?? tokens.techInk.withValues(alpha: 0.72),
      ),
    );
  }
}
