import 'package:flutter/material.dart';

import '../models/voice.dart';
import '../theme/app_tokens.dart';
import 'app_card.dart';
import 'waveform.dart';

class VoicePreviewCard extends StatelessWidget {
  const VoicePreviewCard({
    super.key,
    required this.clip,
    required this.playing,
    this.onPlay,
    this.compact = false,
  });

  final VoiceClip? clip;
  final bool playing;
  final VoidCallback? onPlay;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final circleColor = tokens.isMinimal ? tokens.fg : tokens.accent;

    return AppCard(
      accentBorder: !tokens.isMinimal && !compact,
      child: Row(
        children: [
          GestureDetector(
            onTap: clip == null ? null : onPlay,
            behavior: HitTestBehavior.opaque,
            child: Opacity(
              opacity: clip == null ? 0.4 : 1,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: circleColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                  color: tokens.accentInk,
                  size: 21,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  clip?.name ?? '还没有语音',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  clip == null
                      ? '去新建一条'
                      : '${clip!.source.label} · 16 kHz · 单声道',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (!tokens.isMinimal) ...[
            const SizedBox(width: 10),
            Waveform(active: playing, height: 24, bars: 7),
          ] else
            Text(
              playing ? '播放中' : '试听',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: tokens.fg,
                decoration: TextDecoration.underline,
              ),
            ),
        ],
      ),
    );
  }
}
