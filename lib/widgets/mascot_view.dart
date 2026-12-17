import 'package:flutter/material.dart';

/// 吉祥物表情（对应 `assets/art/mascot/<mood>.png`）。
enum MascotMood { calm, smug, thirsty, worried, measuring, sleepy, offline }

class MascotView extends StatelessWidget {
  const MascotView({
    super.key,
    this.size = 62,
    this.mood = MascotMood.calm,
    this.gray = false,
  });

  final double size;
  final MascotMood mood;

  /// 兼容旧调用：灰色 = offline。
  final bool gray;

  @override
  Widget build(BuildContext context) {
    final effective = gray ? MascotMood.offline : mood;
    return ExcludeSemantics(
      child: Image.asset(
        'assets/art/mascot/${effective.name}.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      ),
    );
  }
}
