import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/debug_provider.dart';
import '../providers/device_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_tokens.dart';
import '../utils/copywriting.dart';

enum BannerTone { warning, accent, danger }

class StatusBannerHost extends ConsumerWidget {
  const StatusBannerHost({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final device = ref.watch(deviceProvider);
    final debug = ref.watch(debugProvider);
    final offline =
        debug.forceOffline || (device.paired && !device.online);

    final banners = <Widget>[
      if (offline)
        const StatusBanner(
          text: Copywriting.offlineBanner,
          tone: BannerTone.warning,
        ),
      if (settings.demoMode)
        StatusBanner(
          text: Copywriting.demoBanner,
          tone: BannerTone.accent,
          actionLabel: '退出',
          onAction: () =>
              ref.read(settingsProvider.notifier).setDemoMode(false),
        ),
    ];

    if (banners.isEmpty) return const SizedBox.shrink();
    return Column(mainAxisSize: MainAxisSize.min, children: banners);
  }
}

class StatusBanner extends StatelessWidget {
  const StatusBanner({
    super.key,
    required this.text,
    required this.tone,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final BannerTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final (background, foreground) = switch (tone) {
      BannerTone.warning => (tokens.warnBg, tokens.warn),
      BannerTone.accent => (tokens.orange, Colors.white),
      BannerTone.danger => (tokens.badBg, tokens.bad),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      decoration: BoxDecoration(
        color: tokens.isMinimal ? Colors.white : background,
        border: tokens.isMinimal
            ? Border(bottom: BorderSide(color: tokens.fg))
            : null,
      ),
      child: Row(
        children: [
          Icon(
            tone == BannerTone.accent
                ? Icons.play_circle_outline
                : Icons.info_outline,
            size: 15,
            color: tokens.isMinimal ? tokens.fg : foreground,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: tokens.isMinimal ? tokens.fg : foreground,
              ),
            ),
          ),
          if (actionLabel != null)
            GestureDetector(
              onTap: onAction,
              behavior: HitTestBehavior.opaque,
              child: Text(
                actionLabel!,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: tokens.isMinimal ? tokens.fg : foreground,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
