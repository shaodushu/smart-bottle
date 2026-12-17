import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/device_provider.dart';
import '../theme/app_tokens.dart';
import '../utils/copywriting.dart';
import 'app_icon.dart';

enum BannerTone { warning, danger }

class StatusBannerHost extends ConsumerWidget {
  const StatusBannerHost({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(deviceProvider);
    final offline = device.paired && !device.online;

    final banners = <Widget>[
      if (offline)
        const StatusBanner(
          text: Copywriting.offlineBanner,
          tone: BannerTone.warning,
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
    final (background, foreground, icon) = switch (tone) {
      BannerTone.warning => (
        tokens.warnBg,
        tokens.warnInk,
        AppIcons.warnTriangle,
      ),
      BannerTone.danger => (tokens.badBg, tokens.badInk, AppIcons.errorCircle),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      decoration: BoxDecoration(
        color: background,
        border: Border(
          bottom: BorderSide(color: foreground.withValues(alpha: 0.25)),
        ),
      ),
      child: Row(
        children: [
          AppIcon(icon, size: 15, color: foreground),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: foreground,
              ),
            ),
          ),
          if (actionLabel != null)
            GestureDetector(
              onTap: onAction,
              behavior: HitTestBehavior.opaque,
              child: Semantics(
                button: true,
                label: actionLabel,
                child: Text(
                  actionLabel!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: foreground,
                    decoration: TextDecoration.underline,
                    decorationColor: foreground,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
