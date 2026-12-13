import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../models/voice.dart';
import '../theme/app_layout.dart';
import '../theme/app_tokens.dart';
import 'app_card.dart';
import 'waveform.dart';

class VoicePreviewCard extends StatelessWidget {
  const VoicePreviewCard({super.key, required this.clip});

  final VoiceClip? clip;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final circleColor = tokens.accent;

    return AppCard(
      child: Row(
        children: [
          Opacity(
            opacity: clip == null ? 0.4 : 1,
            child: SizedBox(
              width: AppSize.minTap,
              height: AppSize.minTap,
              child: Center(
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: circleColor,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    CupertinoIcons.music_note,
                    color: tokens.accentInk,
                    size: 20,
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
          const SizedBox(width: 10),
          Waveform(height: 24, bars: 7),
        ],
      ),
    );
  }
}
