import 'package:flutter/cupertino.dart';

import '../models/voice.dart';
import '../theme/app_layout.dart';
import '../theme/app_tokens.dart';

class VoiceSourceSelector extends StatelessWidget {
  const VoiceSourceSelector({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final VoiceSource selected;
  final ValueChanged<VoiceSource> onChanged;

  static const _icons = {
    VoiceSource.builtin: CupertinoIcons.music_note,
    VoiceSource.text: CupertinoIcons.textformat,
    VoiceSource.recording: CupertinoIcons.mic_fill,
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
                child: Container(
                  height: 64,
                  decoration: BoxDecoration(
                    color: isSelected ? tokens.accent : tokens.card,
                    borderRadius: BorderRadius.circular(AppRadius.button),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _icons[source],
                        size: 18,
                        color: isSelected ? tokens.accentInk : tokens.sub,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        source.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isSelected ? tokens.accentInk : tokens.fg,
                        ),
                      ),
                    ],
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
