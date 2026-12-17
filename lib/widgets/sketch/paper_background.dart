import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';

/// 纸纹底：页面用 `paper_tile.png`，卡片用 `paper_tile_card.png`。
class PaperBackground extends StatelessWidget {
  const PaperBackground({super.key, this.card = false, required this.child});

  final bool card;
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
          scale: 1.6,
        ),
      ),
      child: child,
    );
  }
}
