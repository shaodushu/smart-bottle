import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/water.dart';
import '../../theme/app_tokens.dart';
import '../../providers/device_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/water_provider.dart';
import '../../utils/copywriting.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/sparkline.dart';
import '../../widgets/sketch/blueprint.dart';
import '../../widgets/water_measure_card.dart';

class WaterScreen extends ConsumerStatefulWidget {
  const WaterScreen({super.key, this.autostart = false});

  final bool autostart;

  @override
  ConsumerState<WaterScreen> createState() => _WaterScreenState();
}

class _WaterScreenState extends ConsumerState<WaterScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.autostart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
  }

  Future<void> _measure() async {
    final message = await ref.read(waterProvider.notifier).measure();
    if (message != null && mounted) {
      showAppToast(context, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final state = ref.watch(waterProvider);
    final device = ref.watch(deviceProvider);
    final settings = ref.watch(settingsProvider);
    final offline = !device.online;
    final current = state.current;
    final readings = state.readings;

    return AppPageScaffold(
      title: '水质',
      children: [
        if (!device.tdsActive) ...[
          AppCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIcon(AppIcons.pauseCircle, size: 20, color: tokens.sub),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '暂未开启检测',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: tokens.fg,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const AppChip(label: 'TDS 未入水'),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '探头不在水里，先停测；把探头放进水里会自动恢复检测。',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (current == null)
          const AppCard(
            child: EmptyState(
              title: '还没测过',
              body: Copywriting.waterNoData,
              illustration: 'assets/art/illustrations/hero_water.png',
            ),
          )
        else
          TechHud(
            inset: 5,
            arm: 10,
            child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${current.ppm}',
                      style: Theme.of(context).textTheme.displayMedium,
                    ),
                    const SizedBox(width: 5),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ppm',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 1),
                          const TechTag('TDS · LAB'),
                        ],
                      ),
                    ),
                    const Spacer(),
                    AppChip(
                      label: current.grade.label,
                      tone: _gradeTone(current.grade),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  device.tdsActive
                      ? '${current.dateLabel} · 第 ${state.totalMeasurements} 次测量'
                      : '最近一次 · ${current.dateLabel}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                Sparkline(
                  values: readings.reversed
                      .map((reading) => reading.ppm.toDouble())
                      .toList(),
                  low: settings.waterLow,
                  high: settings.waterHigh,
                ),
                const SizedBox(height: 6),
                Text(
                  '纵轴从 0 起 · 阈值 ${settings.waterLow}/${settings.waterHigh} ppm',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          ),
        const SizedBox(height: 12),
        WaterMeasureCard(
          state: state.measureState,
          offline: offline,
          tdsActive: device.tdsActive,
          onMeasure: _measure,
        ),
        const AppSectionLabel('最近记录'),
        if (readings.isEmpty)
          AppCard(
            child: Text(
              '还没有水质记录。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else
          AppList(
            children: [
              for (var i = 0; i < readings.length; i++)
                AppListRow(
                  title: '${readings[i].ppm} ppm',
                  subtitle: readings[i].dateLabel,
                  isLast: i == readings.length - 1,
                  trailing: AppChip(
                    label: readings[i].grade.label,
                    tone: _gradeTone(readings[i].grade),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 16),
        Text(
          Copywriting.waterDisclaimer,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  AppChipTone _gradeTone(WaterGrade grade) {
    switch (grade) {
      case WaterGrade.good:
        return AppChipTone.good;
      case WaterGrade.medium:
        return AppChipTone.warn;
      case WaterGrade.bad:
        return AppChipTone.bad;
    }
  }
}
