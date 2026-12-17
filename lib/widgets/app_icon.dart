import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// 手绘图标名称（对应 `assets/icons/<name>.png`，含 2.0x/3.0x）。
abstract final class AppIcons {
  static const chevronRight = 'chevron_right';
  static const chevronLeft = 'chevron_left';
  static const chevronUp = 'chevron_up';
  static const chevronDown = 'chevron_down';
  static const backArrow = 'back_arrow';
  static const plus = 'plus';
  static const minus = 'minus';
  static const close = 'close';
  static const circle = 'circle';
  static const checkCircle = 'check_circle';
  static const refresh = 'refresh';
  static const undo = 'undo';
  static const infoCircle = 'info_circle';
  static const warnTriangle = 'warn_triangle';
  static const errorCircle = 'error_circle';
  static const octagonX = 'octagon_x';
  static const wifi = 'wifi';
  static const bluetooth = 'bluetooth';
  static const lock = 'lock';
  static const mail = 'mail';
  static const eye = 'eye';
  static const eyeOff = 'eye_off';
  static const sealCheck = 'seal_check';
  static const chatBubble = 'chat_bubble';
  static const mic = 'mic';
  static const play = 'play';
  static const stop = 'stop';
  static const pauseCircle = 'pause_circle';
  static const playCircle = 'play_circle';
  static const musicNote = 'music_note';
  static const textformat = 'textformat';
  static const number = 'number';
  static const camera = 'camera';
  static const photo = 'photo';
  static const pencil = 'pencil';
  static const trash = 'trash';
  static const rectangleStack = 'rectangle_stack';
  static const squareArrowRight = 'square_arrow_right';
  static const arrowUp = 'arrow_up';
  static const home = 'home';
  static const homeFill = 'home_fill';
  static const drop = 'drop';
  static const dropFill = 'drop_fill';
  static const posture = 'posture';
  static const postureFill = 'posture_fill';
  static const profile = 'profile';
  static const profileFill = 'profile_fill';
}

/// 手绘位图图标：单色墨线 PNG，用 [color] 按 `srcIn` 统一着色。
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.name, {
    super.key,
    this.size = 20,
    this.color,
    this.semanticLabel,
  });

  final String name;
  final double size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/icons/$name.png',
      width: size,
      height: size,
      color: color ?? context.tokens.fg,
      colorBlendMode: BlendMode.srcIn,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      semanticLabel: semanticLabel,
      excludeFromSemantics: semanticLabel == null,
    );
  }
}
