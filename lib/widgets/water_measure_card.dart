import 'package:flutter/material.dart';

import '../models/async_status.dart';
import '../theme/app_layout.dart';
import '../theme/app_tokens.dart';
import 'app_button.dart';
import 'app_card.dart';
import 'mascot_view.dart';
import 'sketch/blueprint.dart';

class WaterMeasureCard extends StatelessWidget {
  const WaterMeasureCard({
    super.key,
    required this.state,
    required this.onMeasure,
    this.offline = false,
    this.tdsActive = true,
  });

  final WaterMeasureState state;
  final VoidCallback onMeasure;
  final bool offline;

  /// false = TDS 探头不在水里（暂未开启检测）。
  final bool tdsActive;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final busy = state.isBusy;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state is WaterMeasureMeasuring)
            _MeasuringBody(state: state as WaterMeasureMeasuring)
          else if (state is WaterMeasureTimeout)
            _ErrorBody(
              title: '设备没有响应',
              body: '靠近一点再试，别自动重试。',
              onRetry: onMeasure,
            )
          else if (state is WaterMeasureInvalid)
            _ErrorBody(
              title: '读数无效',
              body: '探头没碰到水，或者读数超出范围。',
              onRetry: onMeasure,
            )
          else if (!tdsActive || state is WaterMeasureNotReady)
            _ErrorBody(
              title: '暂未开启检测',
              body: 'TDS 探头不在水里，先把探头放进水里再测；没入水不会记录数据。',
              onRetry: onMeasure,
            )
          else if (offline || state is WaterMeasureOffline)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '设备离线，测不了',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: tokens.fg,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '把托盘通电，等心跳恢复再试。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                AppButton(label: '测一次', onPressed: null, expand: true),
              ],
            )
          else
            AppButton(
              label: state is WaterMeasureSuccess ? '再测一次' : '测一次',
              onPressed: busy ? null : onMeasure,
              expand: true,
            ),
        ],
      ),
    );
  }
}

class _MeasuringBody extends StatelessWidget {
  const _MeasuringBody({required this.state});

  final WaterMeasureMeasuring state;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const TechHud(
              inset: -3,
              arm: 7,
              child: Padding(
                padding: EdgeInsets.all(4),
                child: MascotView(size: 42, mood: MascotMood.measuring),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '测量中…',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: tokens.fg,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text('探头别离开水。', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            Text(
              '还有 ${state.secondsLeft} 秒',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.chip),
          child: Stack(
            children: [
              LinearProgressIndicator(
                value: state.progress.clamp(0, 1),
                minHeight: 8,
                backgroundColor: tokens.grayBg,
                color: tokens.accent,
              ),
              Positioned.fill(
                child: ScanLine(
                  height: 8,
                  vertical: false,
                  radius: AppRadius.chip,
                  duration: const Duration(milliseconds: 1600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppButton(label: '测量中，请稍等', onPressed: null, expand: true),
      ],
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({
    required this.title,
    required this.body,
    required this.onRetry,
  });

  final String title;
  final String body;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: tokens.bad,
          ),
        ),
        const SizedBox(height: 4),
        Text(body, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        AppButton(label: '再试一次', onPressed: onRetry, expand: true),
      ],
    );
  }
}
