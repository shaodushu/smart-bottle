import 'package:flutter/material.dart';

import '../models/voice.dart';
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
    VoiceSource.builtin: Icons.library_music_outlined,
    VoiceSource.text: Icons.text_fields,
    VoiceSource.recording: Icons.mic_none,
    VoiceSource.upload: Icons.upload_file,
  };

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final values = VoiceSource.values;
    return Row(
      children: List.generate(values.length, (index) {
        final source = values[index];
        final isSelected = source == selected;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: index == values.length - 1 ? 0 : 8),
            child: GestureDetector(
              onTap: () => onChanged(source),
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: 64,
                decoration: BoxDecoration(
                  color: isSelected
                      ? (tokens.isMinimal ? tokens.fg : tokens.accent)
                      : tokens.card,
                  borderRadius: tokens.isMinimal
                      ? BorderRadius.zero
                      : BorderRadius.circular(14),
                  border: Border.all(
                    color: isSelected
                        ? (tokens.isMinimal ? tokens.fg : tokens.accent)
                        : tokens.line,
                  ),
                  boxShadow: isSelected ? tokens.buttonShadow : null,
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
        );
      }),
    );
  }
}
