import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import 'blueprint.dart';

/// 纸纹底 + 低透明度方格纸：页面用 `paper_tile.png`，卡片用 `paper_tile_card.png`。
///
/// 方格层叠在纸纹之上、内容之下（`blueprint.dart`），让整屏带“工程手账”的
/// 精密底纹；不改变纸色与纸纹素材。
class PaperBackground extends StatelessWidget {
  const PaperBackground({
    super.key,
    this.card = false,
    this.showGrid = true,
    required this.child,
  });

  final bool card;
  final bool showGrid;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: card ? tokens.card : tokens.screenBg,
        image: DecorationImage(
          image: AssetImage(
            card
                ? 'assets/paper/paper_tile_card.png'
                : 'assets/paper/paper_tile.png',
          ),
          repeat: ImageRepeat.repeat,
          fit: BoxFit.none,
          alignment: Alignment.topLeft,
          scale: 2.4, // 放大纸纹让颗粒更细腻
        ),
      ),
      child: showGrid
          ? Stack(fit: StackFit.passthrough, children: [
              const Positioned.fill(child: BlueprintGrid(alpha: 0.5)),
              child,
            ])
          : child,
    );
  }
}
