import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/bootstrap_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/wifi_provisioning_provider.dart';
import '../../router/route_paths.dart';
import '../../services/ble/wifi_provisioner.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../auth/auth_widgets.dart';

/// 把家庭 WiFi 通过 BLE 写入设备。
///
/// 标准接入流程先配网、等设备联网激活，再回 [ClaimDeviceScreen] 用邮件认领码
/// 绑定（`thenClaim: true`）。已绑定设备改 WiFi 时走原流程，直接回首页。
class WifiSetupScreen extends ConsumerStatefulWidget {
  const WifiSetupScreen({
    super.key,
    required this.deviceId,
    this.thenClaim = false,
  });

  final String deviceId;
  final bool thenClaim;

  @override
  ConsumerState<WifiSetupScreen> createState() => _WifiSetupScreenState();
}

class _WifiSetupScreenState extends ConsumerState<WifiSetupScreen> {
  late final TextEditingController _ssidController;
  late final TextEditingController _passwordController;
  late final FocusNode _ssidFocus;
  late final FocusNode _passwordFocus;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _ssidController = TextEditingController()..addListener(_syncFocus);
    _passwordController = TextEditingController();
    _ssidFocus = FocusNode()..addListener(_syncFocus);
    _passwordFocus = FocusNode()..addListener(_syncFocus);
    Future.microtask(() => ref.read(wifiProvisioningProvider.notifier).scan());
  }

  void _syncFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ssidController.dispose();
    _passwordController.dispose();
    _ssidFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(wifiProvisioningProvider);
    final notifier = ref.read(wifiProvisioningProvider.notifier);
    final busy = state.scanning || state.writing;
    final canProvision =
        state.selected != null &&
        !busy &&
        _ssidController.text.trim().isNotEmpty;

    ref.listen(wifiProvisioningProvider, (previous, next) {
      if (next.stage == WifiProvisionStage.success && mounted) {
        showAppToast(context, 'WiFi 已写入，设备正在重启', tone: AppToastTone.success);
        _finish();
      }
    });

    return AppPageScaffold(
      title: '连接设备 WiFi',
      children: [
        Text(
          widget.thenClaim
              ? '正在为 ${widget.deviceId} 配网。设备只支持 2.4G WiFi，'
                    '写入后会自动重启并联网，下一步再认领到账号。'
              : '已绑定 ${widget.deviceId}。设备只支持 2.4G WiFi，'
                    'WiFi 名称和密码会通过蓝牙写入设备，不会上传到服务器。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        AppSectionLabel('附近的设备'),
        if (state.scanning)
          const AppCard(
            child: Row(
              children: [
                CupertinoActivityIndicator(),
                SizedBox(width: 12),
                Expanded(child: Text('正在搜索附近的设备…')),
              ],
            ),
          )
        else if (state.devices.isEmpty)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.error ?? '没找到设备',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                AppButton(
                  label: '重新扫描',
                  icon: CupertinoIcons.arrow_clockwise,
                  expand: true,
                  onPressed: () => notifier.scan(),
                ),
              ],
            ),
          )
        else
          AppList(
            children: [
              for (var i = 0; i < state.devices.length; i++)
                _DeviceRow(
                  device: state.devices[i],
                  selected: state.selectedId == state.devices[i].id,
                  enabled: !busy,
                  isLast: i == state.devices.length - 1,
                  onTap: () => notifier.select(state.devices[i].id),
                ),
            ],
          ),
        if (state.devices.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: busy ? null : () => notifier.scan(),
              child: const Text('重新扫描'),
            ),
          ),
        AppSectionLabel('家庭 WiFi'),
        AuthGroupCard(
          focused: _ssidFocus.hasFocus || _passwordFocus.hasFocus,
          child: Column(
            children: [
              AuthFieldRow(
                controller: _ssidController,
                focusNode: _ssidFocus,
                icon: CupertinoIcons.wifi,
                hint: 'WiFi 名称（2.4G）',
                focused: _ssidFocus.hasFocus,
                enabled: !busy,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _passwordFocus.requestFocus(),
              ),
              const AuthGroupDivider(),
              AuthFieldRow(
                controller: _passwordController,
                focusNode: _passwordFocus,
                icon: CupertinoIcons.lock,
                hint: 'WiFi 密码',
                focused: _passwordFocus.hasFocus,
                enabled: !busy,
                obscure: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '密码只在手机和设备之间传输，保存在设备本地。'
          '写入成功后设备会自动重启并连接这个 WiFi。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (state.error != null && state.devices.isNotEmpty) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AuthErrorBox(message: state.error!),
          ),
        ],
        const SizedBox(height: 14),
        AppButton(
          label: state.writing ? '正在写入…' : '写入设备并完成',
          loading: state.writing,
          expand: true,
          onPressed: canProvision ? _submit : null,
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: busy ? null : _finish,
            child: const Text('跳过，稍后设置'),
          ),
        ),
        Text(
          '打开手机蓝牙，靠近设备再试。设备重启后如果连不上 WiFi，会重新进入配对模式。',
          style: TextStyle(
            fontSize: 13,
            height: 1.6,
            color: context.tokens.sub,
          ),
        ),
      ],
    );
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final ssid = _ssidController.text.trim();
    if (ssid.isEmpty) {
      showAppToast(context, '请填写 WiFi 名称', tone: AppToastTone.error);
      return;
    }
    await ref
        .read(wifiProvisioningProvider.notifier)
        .provision(ssid: ssid, password: _passwordController.text);
  }

  Future<void> _finish() async {
    if (_navigated) return;
    _navigated = true;
    if (widget.thenClaim) {
      if (!mounted) return;
      context.go(
        '${RoutePaths.claimDevice}?device=${Uri.encodeQueryComponent(widget.deviceId)}',
      );
      return;
    }
    await ref.read(settingsProvider.notifier).completeOnboarding();
    ref.read(bootstrapProvider.notifier).refresh();
    if (!mounted) return;
    context.go(RoutePaths.home);
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.device,
    required this.selected,
    required this.enabled,
    required this.isLast,
    required this.onTap,
  });

  final ProvisioningDevice device;
  final bool selected;
  final bool enabled;
  final bool isLast;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AppListRow(
      title: device.name,
      subtitle: '信号 ${device.rssi} dBm',
      isLast: isLast,
      onTap: enabled ? onTap : null,
      leading: Icon(
        CupertinoIcons.bluetooth,
        size: 20,
        color: selected ? tokens.accent : tokens.sub,
      ),
      trailing: selected
          ? Icon(
              CupertinoIcons.checkmark_circle_fill,
              size: 20,
              color: tokens.accent,
            )
          : null,
    );
  }
}
