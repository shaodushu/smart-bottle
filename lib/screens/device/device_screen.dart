import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/device_provider.dart';
import '../../providers/settings_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_slider.dart';
import '../../widgets/app_switch.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/empty_state.dart';

class DeviceScreen extends ConsumerStatefulWidget {
  const DeviceScreen({super.key});

  @override
  ConsumerState<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends ConsumerState<DeviceScreen> {
  late double _volume;

  @override
  void initState() {
    super.initState();
    _volume = ref.read(settingsProvider).volume.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final settings = ref.watch(settingsProvider);
    final device = ref.watch(deviceProvider);
    final offline = !device.online;

    if (!device.paired) {
      return AppPageScaffold(
        title: '设备',
        children: [
          AppCard(
            child: EmptyState(
              title: '还没有绑定设备',
              body: '绑定后这里会显示托盘在线状态、台面重量和校准入口。',
              hint: '在「添加设备」里输入设备 ID 和绑定码。',
            ),
          ),
          const SizedBox(height: 12),
          AppButton(
            label: '添加设备',
            expand: true,
            onPressed: () => context.push(RoutePaths.addDevice),
          ),
        ],
      );
    }

    return AppPageScaffold(
      title: '设备',
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: offline ? tokens.bad : tokens.good,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      device.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  AppChip(
                    label: device.signal,
                    tone: offline
                        ? AppChipTone.gray
                        : switch (device.signal) {
                            '强' => AppChipTone.good,
                            '中' => AppChipTone.warn,
                            '弱' => AppChipTone.bad,
                            _ => AppChipTone.gray,
                          },
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '${device.lastHeartbeatLabel}心跳 · '
                '${offline ? '离线' : '在线'} · ${device.ssid}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${device.weightG}',
                    style: TextStyle(
                      fontSize: 38,
                      fontWeight: FontWeight.w700,
                      height: 1,
                      color: offline ? tokens.sub : tokens.fg,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      'g',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text('台面重量', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 2),
              Text(
                '剩余 ${device.waterRemainingMl} ml / 容量 '
                '${device.bottleCapacityMl} ml',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const AppSectionLabel('声音'),
        AppCard(
          child: Column(
            children: [
              Row(
                children: [
                  Text('音量', style: Theme.of(context).textTheme.titleSmall),
                  const Spacer(),
                  Text(
                    settings.muted ? '静音' : '${_volume.round()}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: tokens.fg,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              AppSlider(
                value: _volume,
                enabled: !settings.muted,
                onChanged: (value) => setState(() => _volume = value),
                onChangeEnd: (value) => _commitVolume(value),
              ),
              Row(
                children: [
                  Text('一键静音', style: Theme.of(context).textTheme.titleSmall),
                  const Spacer(),
                  AppSwitch(
                    value: settings.muted,
                    onChanged: (value) => _apply(
                      ref.read(settingsProvider.notifier).setMuted(value),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '静音是「别烦我」，不是音量 0；静音时连兜底音也不播。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const AppSectionLabel('校准'),
        AppList(
          children: [
            AppListRow(
              title: '空杯归零',
              subtitle: '把空杯放上去，点一下重新归零',
              trailing: Icon(
                CupertinoIcons.chevron_forward,
                size: 18,
                color: offline ? tokens.line : tokens.sub,
              ),
              onTap: offline ? null : _zero,
            ),
            AppListRow(
              title: '砝码校准',
              isLast: true,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '误差 ${device.calibrationErrorG.toStringAsFixed(1)} g',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    CupertinoIcons.chevron_forward,
                    size: 18,
                    color: offline ? tokens.line : tokens.sub,
                  ),
                ],
              ),
              onTap: offline ? null : _calibrate,
            ),
          ],
        ),
        const SizedBox(height: 12),
        AppButton(
          label: '重新配网 / 添加设备',
          variant: AppButtonVariant.ghost,
          expand: true,
          onPressed: () => context.push(RoutePaths.addDevice),
        ),
        const SizedBox(height: 12),
        AppButton(
          label: '解绑设备 · 清空本地数据',
          variant: AppButtonVariant.danger,
          expand: true,
          onPressed: _confirmUnbind,
        ),
        const SizedBox(height: 16),
        Text(
          offline
              ? '设备离线：校准和测量不可用，先检查电源和路由器。'
              : '设备在线：校准结果存设备，换网络在配网页重填，不重烧固件。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Future<void> _commitVolume(double value) async {
    final message = await ref
        .read(settingsProvider.notifier)
        .setVolume(value.round());
    if (message != null && mounted) showAppToast(context, message);
  }

  Future<void> _apply(Future<String?> future) async {
    final message = await future;
    if (message != null && mounted) showAppToast(context, message);
  }

  Future<void> _zero() async {
    final device = ref.read(deviceProvider);
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('空杯归零？'),
        content: Text(
          '请先确认托盘上没有杯子或水。当前读数 ${device.weightG} g，'
          '归零后之后的水量都从这个重量开始算。',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('归零'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final message = await ref.read(deviceProvider.notifier).zero();
    if (!mounted) return;
    if (message == null) {
      showAppToast(context, '已空杯归零', tone: AppToastTone.success);
    } else {
      showAppToast(context, message, tone: AppToastTone.error);
    }
  }

  Future<void> _calibrate() async {
    final device = ref.read(deviceProvider);
    final controller = TextEditingController(text: '200');
    String? inputError;
    final knownG = await showCupertinoDialog<double>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return CupertinoAlertDialog(
              title: const Text('砝码校准'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '把已知重量的砝码放在托盘中央，输入克数后开始校准。'
                    '当前读数 ${device.weightG} g。',
                  ),
                  const SizedBox(height: 10),
                  CupertinoTextField(
                    controller: controller,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textAlign: TextAlign.center,
                    placeholder: '砝码重量 (g)',
                    onChanged: (_) {
                      if (inputError != null) {
                        setDialogState(() => inputError = null);
                      }
                    },
                  ),
                  if (inputError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      inputError!,
                      style: const TextStyle(
                        color: CupertinoColors.systemRed,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                CupertinoDialogAction(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('取消'),
                ),
                CupertinoDialogAction(
                  isDefaultAction: true,
                  onPressed: () {
                    final parsed = double.tryParse(controller.text.trim());
                    if (parsed == null || parsed < 10 || parsed > 5000) {
                      setDialogState(
                        () => inputError = '请输入 10–5000 g 的砝码重量',
                      );
                      return;
                    }
                    Navigator.of(dialogContext).pop(parsed);
                  },
                  child: const Text('开始校准'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    if (knownG == null || !mounted) return;
    final message = await ref.read(deviceProvider.notifier).calibrate(knownG);
    if (!mounted) return;
    if (message == null) {
      final label = knownG == knownG.roundToDouble()
          ? knownG.toStringAsFixed(0)
          : knownG.toStringAsFixed(1);
      showAppToast(context, '校准完成：$label g', tone: AppToastTone.success);
    } else {
      showAppToast(context, message, tone: AppToastTone.error);
    }
  }

  Future<void> _confirmUnbind() async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('解绑设备？'),
        content: const Text('会清空本地设备绑定，回到添加设备。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('解绑'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(deviceProvider.notifier).unbind();
    if (mounted) context.go(RoutePaths.addDevice);
  }
}
