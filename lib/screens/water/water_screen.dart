import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/water.dart';
import '../../providers/debug_provider.dart';
import '../../providers/device_provider.dart';
import '../../providers/water_provider.dart';
import '../../utils/copywriting.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/sparkline.dart';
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
    final state = ref.watch(waterProvider);
    final debug = ref.watch(debugProvider);
    final device = ref.watch(deviceProvider);
    final offline = debug.forceOffline || !device.online;
    final empty = debug.emptyToday;
    final current = empty ? null : state.current;
    final readings = empty ? const <WaterReading>[] : state.readings;

    return PageScaffold(
      title: '水质',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          if (current == null)
            const AppCard(
              child: EmptyState(title: '还没测过', body: Copywriting.waterNoData),
            )
          else
            AppCard(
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
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Text(
                          'ppm',
                          style: Theme.of(context).textTheme.bodySmall,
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
                    '${current.dateLabel} · 第 ${state.totalMeasurements} 次测量',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  Sparkline(
                    values: readings.reversed
                        .map((reading) => reading.ppm.toDouble())
                        .toList(),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          WaterMeasureCard(
            state: state.measureState,
            offline: offline,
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
      ),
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
