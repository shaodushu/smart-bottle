import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/settings_provider.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';

/// 数据设置二级页：水质分级阈值与本地保留，不再用底部弹层改阈值。
class DataSettingsScreen extends ConsumerStatefulWidget {
  const DataSettingsScreen({super.key});

  @override
  ConsumerState<DataSettingsScreen> createState() => _DataSettingsScreenState();
}

class _DataSettingsScreenState extends ConsumerState<DataSettingsScreen> {
  late int _low;
  late int _high;
  late int _savedLow;
  late int _savedHigh;

  bool get _valid => _low < _high;
  bool get _dirty => _low != _savedLow || _high != _savedHigh;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    _low = _savedLow = settings.waterLow;
    _high = _savedHigh = settings.waterHigh;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AppPageScaffold(
      title: '数据',
      children: [
        const AppSectionLabel('水质分级'),
        AppCard(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ThresholdRow(
                label: '低于算「好」',
                value: _low,
                onChanged: (value) => setState(() => _low = value),
              ),
              const SizedBox(height: 16),
              _ThresholdRow(
                label: '高于算「差」',
                value: _high,
                onChanged: (value) => setState(() => _high = value),
              ),
              if (!_valid) ...[
                const SizedBox(height: 10),
                Text(
                  '上限必须大于下限',
                  style: TextStyle(fontSize: 13, color: tokens.bad),
                ),
              ],
              const SizedBox(height: 20),
              AppButton(
                label: '保存',
                expand: true,
                onPressed: _valid && _dirty ? _save : null,
              ),
            ],
          ),
        ),
        const AppSectionLabel('本地数据'),
        AppList(
          children: [
            AppListRow(
              title: '本地保留',
              subtitle: '历史记录在本机保留 30 天。',
              trailing: _Value(text: '30 天（固定）'),
              isLast: true,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text('阈值只影响之后的记录，不回改历史。', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Future<void> _save() async {
    final message = await ref
        .read(settingsProvider.notifier)
        .setWaterThresholds(_low, _high);
    if (!mounted) return;
    if (message != null) {
      final settings = ref.read(settingsProvider);
      setState(() {
        _low = _savedLow = settings.waterLow;
        _high = _savedHigh = settings.waterHigh;
      });
      showAppToast(context, message);
      return;
    }
    setState(() {
      _savedLow = _low;
      _savedHigh = _high;
    });
    showAppToast(context, '已保存', tone: AppToastTone.success);
  }
}

class _ThresholdRow extends StatelessWidget {
  const _ThresholdRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
            ),
            Text(
              '$value ppm',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: tokens.fg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        CupertinoSlider(
          value: value / 2000,
          activeColor: tokens.accent,
          onChanged: (next) =>
              onChanged(((next * 200).round() * 10).clamp(0, 2000)),
        ),
      ],
    );
  }
}

class _Value extends StatelessWidget {
  const _Value({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        color: tokens.sub,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
