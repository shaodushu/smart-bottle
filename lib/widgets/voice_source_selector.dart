import 'package:flutter/cupertino.dart';

import '../models/voice.dart';
import '../theme/app_tokens.dart';
import 'app_icon.dart';
import 'sketch/sketch_box.dart';

/// 语音来源选择：胶囊分段（图标 + 文字），选中片为白色纸片 + 细线。
class VoiceSourceSelector extends StatelessWidget {
  const VoiceSourceSelector({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final VoiceSource selected;
  final ValueChanged<VoiceSource> onChanged;

  static const _icons = {
    VoiceSource.builtin: AppIcons.musicNote,
    VoiceSource.text: AppIcons.textformat,
    VoiceSource.recording: AppIcons.mic,
  };

  static const _sources = [
    VoiceSource.builtin,
    VoiceSource.text,
    VoiceSource.recording,
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SketchBox(
      fill: tokens.grayBg,
      stroke: tokens.line,
      strokeWidth: 1.0,
      radius: 14,
      seed: 21,
      shadow: false,
      doubleStroke: false,
      padding: const EdgeInsets.all(3),
      child: Row(
        children: [
          for (final source in _sources)
            Expanded(
              child: Semantics(
                button: true,
                inMutuallyExclusiveGroup: true,
                selected: source == selected,
                label: source.label,
                child: GestureDetector(
                  onTap: () => onChanged(source),
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    height: 40,
                    child: source == selected
                        ? SketchBox(
                            fill: tokens.accent,
                            stroke: tokens.fg.withValues(alpha: 0.36),
                            strokeWidth: 1.0,
                            radius: 11,
                            seed: 11,
                            shadow: true,
                            doubleStroke: false,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Center(
                              widthFactor: 1,
                              child: _SourceLabel(
                                icon: _icons[source]!,
                                label: source.label,
                                color: tokens.accentInk,
                              ),
                            ),
                          )
                        : Center(
                            widthFactor: 1,
                            child: _SourceLabel(
                              icon: _icons[source]!,
                              label: source.label,
                              color: tokens.sub,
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

class _SourceLabel extends StatelessWidget {
  const _SourceLabel({
    required this.icon,
    required this.label,
    required this.color,
  });

  final String icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(icon, size: 15, color: color),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: color,
            height: 1.1,
          ),
        ),
      ],
    );
  }
}
