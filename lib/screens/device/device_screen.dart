import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/debug_provider.dart';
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
    final debug = ref.watch(debugProvider);
    final offline = debug.forceOffline || !device.online;

    if (!device.paired) {
      return PageScaffold(
        title: '设备',
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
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
        ),
      );
    }

    return PageScaffold(
      title: '设备',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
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
                      tone: offline ? AppChipTone.bad : AppChipTone.good,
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
                        fontSize: 14,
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
          const AppSectionLabel('校准与演示'),
          AppList(
            children: [
              AppListRow(
                title: '空杯归零',
                subtitle: '把空杯放上去，点一下重新归零',
                trailing: Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: offline ? tokens.line : tokens.sub,
                ),
                onTap: offline ? null : _zero,
              ),
              AppListRow(
                title: '砝码校准',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '误差 ${device.calibrationErrorG.toStringAsFixed(1)} g',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: offline ? tokens.line : tokens.sub,
                    ),
                  ],
                ),
                onTap: offline ? null : _calibrate,
              ),
              AppListRow(
                title: '演示模式',
                subtitle: '压缩时间便于验收演示',
                trailing: AppSwitch(
                  value: settings.demoMode,
                  onChanged: (value) => _apply(
                    ref.read(settingsProvider.notifier).setDemoMode(value),
                  ),
                ),
              ),
              AppListRow(
                title: '抽查周期',
                trailing: Text(
                  settings.demoMode ? '1 分钟 / 轮' : '30 分钟 / 轮',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                isLast: true,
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
      ),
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
    await ref.read(deviceProvider.notifier).zero();
    if (mounted) showAppToast(context, '已空杯归零');
  }

  Future<void> _calibrate() async {
    await ref.read(deviceProvider.notifier).calibrate();
    if (mounted) showAppToast(context, '校准完成');
  }

  Future<void> _confirmUnbind() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('解绑设备？'),
        content: const Text('会清空本地设备绑定和演示数据，回到添加设备。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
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
