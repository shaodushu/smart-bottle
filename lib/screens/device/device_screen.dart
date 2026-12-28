import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/device.dart';
import '../../providers/auth_provider.dart';
import '../../providers/camera_provider.dart';
import '../../providers/device_provider.dart';
import '../../providers/settings_provider.dart';
import '../../router/route_paths.dart';
import '../../screens/auth/auth_common.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_slider.dart';
import '../../widgets/app_switch.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/camera_host_dialog.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/sketch/blueprint.dart';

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

  void _openAddDevice(BuildContext context) {
    requireLoginOr(
      context,
      loggedIn: ref.read(authProvider).isLoggedIn,
      next: RoutePaths.addDevice,
      onLoggedIn: () => context.push(RoutePaths.addDevice),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final settings = ref.watch(settingsProvider);
    final device = ref.watch(deviceProvider);
    final cameraHost = ref.watch(cameraHostProvider);
    final camera = device.hasSeparateCamera ? device.camera : null;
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
              illustration: 'assets/art/illustrations/hero_device.png',
            ),
          ),
          const SizedBox(height: 12),
          AppButton(
            label: '添加设备',
            expand: true,
            onPressed: () => _openAddDevice(context),
          ),
        ],
      );
    }

    return AppPageScaffold(
      title: '设备',
      children: [
        TechHud(
          inset: 5,
          arm: 10,
          child: AppCard(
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
                  SignalBars(signal: offline ? '离线' : device.signal, size: 15),
                  const SizedBox(width: 6),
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
              if (device.specLabel.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  device.specLabel,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${device.weightG}',
                              style: TextStyle(
                                fontSize: 38,
                                fontWeight: FontWeight.w500,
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
                        const SizedBox(height: 6),
                        const TechTag('LOAD CELL'),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset(
                        'assets/art/illustrations/hero_device.png',
                        width: 76,
                        height: 76,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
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
                      fontWeight: FontWeight.w500,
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
              trailing: AppIcon(
                AppIcons.chevronRight,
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
                  AppIcon(
                    AppIcons.chevronRight,
                    size: 18,
                    color: offline ? tokens.line : tokens.sub,
                  ),
                ],
              ),
              onTap: offline ? null : _calibrate,
            ),
          ],
        ),
        const AppSectionLabel('摄像头'),
        AppList(
          children: [
            if (camera != null)
              AppListRow(
                title: camera.name.isNotEmpty ? camera.name : '独立摄像头',
                subtitle: _cameraSubtitle(camera),
                trailing: AppChip(
                  label: camera.online ? '在线' : '离线',
                  tone: camera.online ? AppChipTone.good : AppChipTone.gray,
                ),
              ),
            AppListRow(
              title: '局域网地址',
              subtitle: camera != null
                  ? '同 Wi-Fi 下直连独立摄像头查看实时画面'
                  : '同 Wi-Fi 下直连摄像头查看实时画面',
              isLast: true,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    cameraHost ?? '自动扫描',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(width: 2),
                  AppIcon(
                    AppIcons.chevronRight,
                    size: 18,
                    color: tokens.sub,
                  ),
                ],
              ),
              onTap: _editCameraHost,
            ),
          ],
        ),
        const SizedBox(height: 12),
        AppButton(
          label: '重新配网 / 添加设备',
          variant: AppButtonVariant.ghost,
          expand: true,
          onPressed: () => _openAddDevice(context),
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
    final confirmed = await showAppConfirmDialog(
      context,
      title: '空杯归零？',
      message:
          '请先确认托盘上没有杯子或水。当前读数 ${device.weightG} g，'
          '归零后之后的水量都从这个重量开始算。',
      confirmLabel: '归零',
      destructive: true,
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
    final input = await showAppInputDialog(
      context,
      title: '砝码校准',
      message:
          '把已知重量的砝码放在托盘中央，输入克数后开始校准。'
          '当前读数 ${device.weightG} g。',
      controller: controller,
      placeholder: '砝码重量 (g)',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.center,
      confirmLabel: '开始校准',
      validator: (value) {
        final parsed = double.tryParse(value);
        if (parsed == null || parsed < 10 || parsed > 5000) {
          return '请输入 10–5000 g 的砝码重量';
        }
        return null;
      },
    );
    final knownG = double.tryParse(input ?? '');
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

  Future<void> _editCameraHost() async {
    final result = await showCameraHostDialog(context, ref);
    if (result == null || !mounted) return;
    if (result.isEmpty) {
      showAppToast(context, '已清除摄像头地址，将自动扫描');
    } else {
      showAppToast(context, '摄像头地址已设为 $result', tone: AppToastTone.success);
    }
  }

  Future<void> _confirmUnbind() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: '解绑设备？',
      message: '会清空本地设备绑定，回到添加设备。',
      confirmLabel: '解绑',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    await ref.read(deviceProvider.notifier).unbind();
    if (mounted) context.go(RoutePaths.addDevice);
  }
}

/// 已关联独立摄像头时的副标题：固件与 IP（IP 未上报时给出提示）。
String _cameraSubtitle(DeviceCamera camera) {
  final parts = <String>[
    if (camera.name.isNotEmpty) '独立摄像头',
    if (camera.fwVersion.isNotEmpty) '固件 ${camera.firmwareLabel}',
    'IP ${camera.ipAddress.isNotEmpty ? camera.ipAddress : '未上报'}',
  ];
  return parts.join(' · ');
}
