import 'package:flutter/cupertino.dart';

import '../models/voice.dart';
import '../theme/app_layout.dart';
import '../theme/app_tokens.dart';
import 'app_icon.dart';
import 'sketch/sketch_box.dart';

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
    final values = _sources;
    return Row(
      children: List.generate(values.length, (index) {
        final source = values[index];
        final isSelected = source == selected;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: index == values.length - 1 ? 0 : 8),
            child: Semantics(
              button: true,
              selected: isSelected,
              label: source.label,
              child: GestureDetector(
                onTap: () => onChanged(source),
                behavior: HitTestBehavior.opaque,
                child: SizedBox(
                  height: 64,
                  child: SketchBox(
                    fill: isSelected ? tokens.accent : tokens.card,
                    stroke: isSelected
                        ? tokens.fg.withValues(alpha: 0.7)
                        : tokens.fg.withValues(alpha: 0.45),
                    strokeWidth: 1.4,
                    radius: AppRadius.button,
                    seed: 11,
                    shadow: isSelected,
                    doubleStroke: false,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppIcon(
                          _icons[source]!,
                          size: 18,
                          color: isSelected ? tokens.accentInk : tokens.sub,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          source.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: isSelected ? tokens.accentInk : tokens.fg,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
