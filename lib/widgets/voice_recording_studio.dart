import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_layout.dart';
import '../theme/app_tokens.dart';
import 'sketch/blueprint.dart';
import 'app_button.dart';
import 'app_card.dart';
import 'app_icon.dart';
import 'sketch/sketch_box.dart';

/// 「新建语音 → 录音」页的录音工作台：
/// 空闲时是大话筒 + 开始录音；录音中显示参考式控制条（× 取消 / 波形 / ↑ 确认）；
/// 录完显示试听 / 重新录制，保存后才会进入语音库。
class VoiceRecordingStudio extends StatelessWidget {
  const VoiceRecordingStudio({
    super.key,
    required this.isRecording,
    required this.elapsedSeconds,
    required this.hasClip,
    required this.clipSeconds,
    required this.isPreviewing,
    required this.onStart,
    required this.onCancel,
    required this.onConfirm,
    required this.onPreview,
    required this.onReRecord,
  });

  final bool isRecording;
  final int elapsedSeconds;
  final bool hasClip;
  final double clipSeconds;
  final bool isPreviewing;
  final VoidCallback onStart;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  final VoidCallback onPreview;
  final VoidCallback onReRecord;

  String get _clock {
    final s = elapsedSeconds.clamp(0, 599);
    return '${(s ~/ 60).toString().padLeft(1, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (isRecording) {
      return _RecordingBar(
        clock: _clock,
        onCancel: onCancel,
        onConfirm: onConfirm,
      );
    }
    if (hasClip) {
      return _RecordedCard(
        clipSeconds: clipSeconds,
        isPreviewing: isPreviewing,
        onPreview: onPreview,
        onReRecord: onReRecord,
      );
    }
    return _IdleMic(onStart: onStart);
  }
}

class _IdleMic extends StatelessWidget {
  const _IdleMic({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      children: [
        const SizedBox(height: 6),
        GestureDetector(
          onTap: onStart,
          behavior: HitTestBehavior.opaque,
          child: Semantics(
            button: true,
            label: '开始录音',
            child: TechHud(
              inset: -4,
              arm: 12,
              child: CustomPaint(
                size: const Size(170, 186),
                painter: _MicPainter(
                  accent: tokens.accent,
                  soft: tokens.accentSoft,
                  ink: tokens.accentInk,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text('点击话筒开始录音', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Text(
          '建议 1–5 秒；录完先试听，保存后才会出现在语音库',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 18),
        AppButton(
          label: '开始录音',
          icon: AppIcons.mic,
          expand: true,
          onPressed: onStart,
        ),
        const SizedBox(height: 14),
        Text(
          '录音会存到后台并跟设备绑定；保存后设为当前提醒音。',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// 参考「语音消息」的录音控制条：左 × 取消、中间波形、右 ↑ 确认。
class _RecordingBar extends StatelessWidget {
  const _RecordingBar({
    required this.clock,
    required this.onCancel,
    required this.onConfirm,
  });

  final String clock;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      children: [
        const SizedBox(height: 12),
        Text('正在录音…', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 14),
        SketchBox(
          fill: tokens.card,
          stroke: tokens.fg.withValues(alpha: 0.78),
          strokeWidth: 1.8,
          radius: 24,
          seed: 14,
          shadow: true,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              _BarButton(
                icon: AppIcons.close,
                label: '取消录音',
                onTap: onCancel,
                translucent: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  children: [
                    _RecordingWave(color: tokens.accent),
                    const SizedBox(height: 6),
                    Text(
                      '点右侧箭头确认，左侧叉号取消',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: tokens.sub,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _BarButton(
                icon: AppIcons.arrowUp,
                label: '确认录音',
                onTap: onConfirm,
                translucent: false,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '最长 60 秒 · 当前 $clock',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Text(
          '点 ✕ 取消这段录音；点 ↑ 确认，然后可以试听，保存后才会出现在语音库。',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.translucent,
  });

  final String icon;
  final String label;
  final VoidCallback onTap;
  final bool translucent;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final fill = translucent ? tokens.grayBg : tokens.accent;
    final fg = translucent ? tokens.sub : tokens.accentInk;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 46,
          height: 46,
          child: SketchBox(
            fill: fill,
            stroke: tokens.fg.withValues(alpha: 0.65),
            strokeWidth: 1.4,
            radius: 23,
            seed: 5,
            shadow: !translucent,
            doubleStroke: false,
            child: Center(child: AppIcon(icon, size: 20, color: fg)),
          ),
        ),
      ),
    );
  }
}

class _RecordedCard extends StatelessWidget {
  const _RecordedCard({
    required this.clipSeconds,
    required this.isPreviewing,
    required this.onPreview,
    required this.onReRecord,
  });

  final double clipSeconds;
  final bool isPreviewing;
  final VoidCallback onPreview;
  final VoidCallback onReRecord;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      children: [
        AppCard(
          child: Row(
            children: [
              SizedBox(
                width: AppSize.minTap,
                height: AppSize.minTap,
                child: Center(
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: SketchBox(
                      fill: tokens.accent,
                      stroke: tokens.fg.withValues(alpha: 0.7),
                      strokeWidth: 1.3,
                      radius: 18,
                      seed: 7,
                      shadow: false,
                      doubleStroke: false,
                      child: Center(
                        child: AppIcon(
                          AppIcons.mic,
                          color: tokens.accentInk,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('录音完成', style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      '${clipSeconds.toStringAsFixed(1)} 秒 · 16 kHz · 单声道',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              AppIcon(AppIcons.sealCheck, size: 22, color: tokens.good),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: AppButton(
                label: isPreviewing ? '停止试听' : '试听',
                icon: isPreviewing ? AppIcons.stop : AppIcons.play,
                expand: true,
                onPressed: onPreview,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AppButton(
                label: '重新录制',
                icon: AppIcons.undo,
                variant: AppButtonVariant.soft,
                expand: true,
                onPressed: onReRecord,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '满意后点右上角「保存」，才会存到后台并出现在语音库；现在只在本页预览。',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// 录音中的动态波形（参考语音消息的等宽点状条）。
class _RecordingWave extends StatefulWidget {
  const _RecordingWave({required this.color});

  final Color color;

  @override
  State<_RecordingWave> createState() => _RecordingWaveState();
}

class _RecordingWaveState extends State<_RecordingWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const bars = 26;
    return SizedBox(
      height: 30,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value * 2 * math.pi;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: List.generate(bars, (i) {
              final phase = i * 0.62;
              final wobble =
                  0.5 +
                  0.5 * math.sin(t * 2 + phase) * math.sin(t + phase * 0.7);
              final h = 6 + 22 * wobble.clamp(0.0, 1.0);
              return Container(
                width: 3,
                height: h,
                decoration: BoxDecoration(
                  color: widget.color.withValues(alpha: 0.55 + 0.45 * wobble),
                  borderRadius: BorderRadius.circular(2),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}

/// 自己画的大话筒：胶囊麦克风 + 弧形托架 + 立杆 + 底座。
class _MicPainter extends CustomPainter {
  const _MicPainter({
    required this.accent,
    required this.soft,
    required this.ink,
  });

  final Color accent;
  final Color soft;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final accentPaint = Paint()
      ..color = accent
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;

    // 背景柔光圆
    canvas.drawCircle(
      Offset(cx, size.height * 0.46),
      size.width * 0.42,
      Paint()..color = soft,
    );

    // 两侧声波弧线
    final ring = Paint()
      ..color = accent.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final r in [size.width * 0.46, size.width * 0.54]) {
      final rect = Rect.fromCircle(
        center: Offset(cx, size.height * 0.44),
        radius: r,
      );
      canvas.drawArc(rect, -0.52, 1.04, false, ring);
      canvas.drawArc(rect, math.pi - 0.52, 1.04, false, ring);
    }

    // 麦克风胶囊
    final capsule = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx, size.height * 0.40),
        width: 46,
        height: 78,
      ),
      const Radius.circular(23),
    );
    canvas.drawRRect(capsule, accentPaint);
    // 胶囊高光
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx - 9, size.height * 0.35),
          width: 8,
          height: 40,
        ),
        const Radius.circular(4),
      ),
      Paint()..color = ink.withValues(alpha: 0.55),
    );

    // 托架（下半圆）
    final cradle = Rect.fromCenter(
      center: Offset(cx, size.height * 0.46),
      width: 92,
      height: 76,
    );
    canvas.drawArc(cradle, 0, math.pi, false, stroke);

    // 立杆 + 底座
    canvas.drawLine(
      Offset(cx, size.height * 0.46 + 38),
      Offset(cx, size.height * 0.86),
      stroke,
    );
    canvas.drawLine(
      Offset(cx - 30, size.height * 0.86),
      Offset(cx + 30, size.height * 0.86),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _MicPainter oldDelegate) =>
      oldDelegate.accent != accent ||
      oldDelegate.soft != soft ||
      oldDelegate.ink != ink;
}
