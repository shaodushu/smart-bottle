import 'package:flutter/material.dart';

import '../models/async_status.dart';
import '../theme/app_tokens.dart';
import 'app_button.dart';
import 'app_card.dart';

class WaterMeasureCard extends StatelessWidget {
  const WaterMeasureCard({
    super.key,
    required this.state,
    required this.onMeasure,
    this.offline = false,
  });

  final WaterMeasureState state;
  final VoidCallback onMeasure;
  final bool offline;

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
          else if (offline || state is WaterMeasureOffline)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '设备离线，测不了',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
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
            Text(
              '测量中…',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: tokens.fg,
              ),
            ),
            const Spacer(),
            Text(
              '还有 ${state.secondsLeft} 秒',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text('探头别离开水。', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(tokens.isMinimal ? 0 : 999),
          child: LinearProgressIndicator(
            value: state.progress.clamp(0, 1),
            minHeight: tokens.isMinimal ? 2 : 8,
            backgroundColor: tokens.grayBg,
            color: tokens.accent,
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
            fontSize: 14,
            fontWeight: FontWeight.w800,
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
