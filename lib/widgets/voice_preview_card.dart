import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/voice.dart';
import '../providers/dependency_providers.dart';
import '../services/voice/voice_player.dart';
import '../theme/app_layout.dart';
import '../theme/app_tokens.dart';
import '../widgets/app_toast.dart';
import 'app_card.dart';
import 'app_icon.dart';
import 'sketch/sketch_box.dart';

/// 「当前语音」卡片：右侧是「试听」按钮，点击后在 App 内播放当前语音。
class VoicePreviewCard extends ConsumerStatefulWidget {
  const VoicePreviewCard({super.key, required this.clip});

  final VoiceClip? clip;

  @override
  ConsumerState<VoicePreviewCard> createState() => _VoicePreviewCardState();
}

class _VoicePreviewCardState extends ConsumerState<VoicePreviewCard> {
  final VoicePlayer _player = VoicePlayer();
  StreamSubscription<void>? _completeSub;
  bool _playing = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _completeSub = _player.onComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
  }

  @override
  void didUpdateWidget(covariant VoicePreviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clip?.id != widget.clip?.id && _playing) {
      _stop();
    }
  }

  @override
  void dispose() {
    _completeSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _stop() async {
    try {
      await _player.stop();
    } catch (_) {
      // ignore
    }
    if (mounted) setState(() => _playing = false);
  }

  Future<void> _togglePreview() async {
    final clip = widget.clip;
    if (clip == null) return;
    if (_playing) {
      await _stop();
      return;
    }
    if (_loading) return;
    if (!clip.hasAudio) {
      showAppToast(context, '这条语音还没有音频文件');
      return;
    }
    setState(() => _loading = true);
    try {
      final bytes = await ref.read(repositoryProvider).voiceAudio(clip.id);
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        showAppToast(context, '这条语音还没有音频文件');
        return;
      }
      await _player.playBytes(bytes);
      if (mounted) setState(() => _playing = true);
    } catch (_) {
      if (mounted) showAppToast(context, '试听失败，检查网络后再试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final clip = widget.clip;
    final circleColor = tokens.accent;

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Opacity(
            opacity: clip == null ? 0.4 : 1,
            child: SizedBox(
              width: AppSize.minTap,
              height: AppSize.minTap,
              child: Center(
                child: SizedBox(
                  width: 34,
                  height: 34,
                  child: SketchBox(
                    fill: circleColor,
                    stroke: tokens.fg.withValues(alpha: 0.65),
                    strokeWidth: 1.1,
                    radius: 18,
                    seed: 7,
                    shadow: false,
                    doubleStroke: false,
                    child: Center(
                      child: AppIcon(
                        AppIcons.musicNote,
                        color: tokens.accentInk,
                        size: 20,
                      ),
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
                      : '${clip.source.label} · 16 kHz · 单声道',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Opacity(
            opacity: clip == null ? 0.4 : 1,
            child: Semantics(
              button: true,
              label: '试听当前语音',
              child: GestureDetector(
                onTap: clip == null ? null : _togglePreview,
                behavior: HitTestBehavior.opaque,
                child: SizedBox(
                  height: 34,
                  child: SketchBox(
                    fill: _playing ? tokens.accent : tokens.accentSoft,
                    stroke: tokens.fg.withValues(alpha: 0.45),
                    strokeWidth: 1.2,
                    radius: 17,
                    seed: 9,
                    shadow: false,
                    doubleStroke: false,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_loading)
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CupertinoActivityIndicator(
                              radius: 7,
                              color: tokens.accent,
                            ),
                          )
                        else
                          AppIcon(
                            _playing ? AppIcons.stop : AppIcons.play,
                            size: 13,
                            color: _playing ? tokens.accentInk : tokens.accent,
                          ),
                        const SizedBox(width: 5),
                        Text(
                          _playing ? '停止' : '试听',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: _playing ? tokens.accentInk : tokens.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
