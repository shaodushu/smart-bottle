import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/api_config.dart';
import '../../providers/bootstrap_provider.dart';
import '../../providers/dependency_providers.dart';
import '../../providers/settings_provider.dart';
import '../../providers/wifi_provisioning_provider.dart';
import '../../services/api/app_api_client.dart';
import '../../router/route_paths.dart';
import '../../services/ble/wifi_provisioner.dart';
import '../../services/wifi/wifi_scanner.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/sketch/blueprint.dart';
import '../../widgets/sketch/sketch_box.dart';
import '../auth/auth_widgets.dart';

// Keep OS WiFi scans out of widget tests and allow platform-specific injection.
final wifiScanProvider = Provider<Future<List<WifiNetwork>> Function()>((ref) => WifiScanner.scan);

/// 把家庭 WiFi 通过 BLE 写入设备。
///
/// 标准接入流程先配网、等设备联网激活，再回 [ClaimDeviceScreen] 用邮件认领码
/// 绑定（`thenClaim: true`）。已绑定设备改 WiFi 时走原流程，直接回首页。
class WifiSetupScreen extends ConsumerStatefulWidget {
  const WifiSetupScreen({
    super.key,
    required this.deviceId,
    this.thenClaim = false,
    this.preferredBleId = '',
  });

  final String deviceId;
  final bool thenClaim;
  /// 添加设备页通过 BLE 识别出的设备 remoteId；扫描命中时自动选中。
  final String preferredBleId;

  @override
  ConsumerState<WifiSetupScreen> createState() => _WifiSetupScreenState();
}

class _WifiSetupScreenState extends ConsumerState<WifiSetupScreen> {
  late final TextEditingController _ssidController;
  late final TextEditingController _passwordController;
  late final FocusNode _ssidFocus;
  late final FocusNode _passwordFocus;
  bool _navigated = false;
  bool _obscurePassword = true;
  bool _wifiDropdownOpen = false;
  bool _scanningWifi = false;
  String? _wifiScanError;
  List<WifiNetwork> _wifiNetworks = const [];

  @override
  void initState() {
    super.initState();
    _ssidController = TextEditingController()..addListener(_syncFocus);
    _passwordController = TextEditingController();
    _ssidFocus = FocusNode()..addListener(_syncFocus);
    _passwordFocus = FocusNode()..addListener(_syncFocus);
    Future.microtask(
      () => ref
          .read(wifiProvisioningProvider.notifier)
          .scan(preferId: widget.preferredBleId),
    );
    // BLE discovers the bottle. Only scan WiFi when the user opens the list.
  }

  /// 按需查找附近 WiFi（只给候选，不强制；2.4G 排前）。
  Future<void> _scanWifi() async {
    if (_scanningWifi) return;
    setState(() {
      _scanningWifi = true;
      _wifiScanError = null;
    });
    final networks = await ref.read(wifiScanProvider)();
    if (!mounted) return;
    setState(() {
      _scanningWifi = false;
      _wifiNetworks = networks;
      _wifiScanError = networks.isEmpty
          ? (WifiScanner.lastError ??
                ((Platform.isAndroid || Platform.isIOS)
                    ? '没扫到附近 WiFi：请确认已允许「位置信息（精确位置）」权限并打开系统定位开关，点「刷新」重试；也可以直接手动输入名称。'
                    : '没找到附近 WiFi，请确认电脑无线网卡已开启。'))
          : null;
    });
  }

  /// 读取当前账号里加密保存的 WiFi，填入表单（不自动联网/不自动写入设备）。
  Future<void> _loadSavedWifi() async {
    try {
      final saved = await ref.read(apiClientProvider).loadSavedWifi();
      if (!mounted) return;
      if (saved.isEmpty) {
        showAppToast(context, '账号里还没有保存过的 WiFi', tone: AppToastTone.error);
        return;
      }
      final latest = saved.first;
      setState(() {
        _ssidController.text = latest.ssid;
        _passwordController.text = latest.password;
      });
      showAppToast(
        context,
        '已填入账号保存的 WiFi：${latest.ssid}',
        tone: AppToastTone.success,
      );
    } catch (_) {
      if (!mounted) return;
      showAppToast(context, '读取账号 WiFi 失败，请检查网络后重试', tone: AppToastTone.error);
    }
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

  /// 附近 WiFi 下拉选择器（点击展开列表，选中后填入 SSID 并收起）。
  Widget _buildWifiDropdown(BuildContext context) {
    final tokens = context.tokens;
    final selected = _ssidController.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () {
            setState(() => _wifiDropdownOpen = !_wifiDropdownOpen);
            if (_wifiDropdownOpen && _wifiNetworks.isEmpty && _wifiScanError == null) {
              _scanWifi();
            }
          },
          behavior: HitTestBehavior.opaque,
          child: SketchBox(
            fill: tokens.card,
            stroke: _wifiDropdownOpen
                ? tokens.accent
                : tokens.fg.withValues(alpha: 0.5),
            strokeWidth: _wifiDropdownOpen ? 1.8 : 1.4,
            radius: 14,
            seed: 9,
            shadow: true,
            doubleStroke: false,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                AppIcon(AppIcons.wifi, size: 18, color: tokens.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    selected.isEmpty ? '选择附近的 WiFi' : selected,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: selected.isEmpty ? tokens.sub : tokens.fg,
                    ),
                  ),
                ),
                AppIcon(
                  _wifiDropdownOpen ? AppIcons.chevronUp : AppIcons.chevronDown,
                  size: 16,
                  color: tokens.sub,
                ),
              ],
            ),
          ),
        ),
        if (_wifiDropdownOpen)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SketchBox(
              fill: tokens.card,
              stroke: tokens.fg.withValues(alpha: 0.45),
              strokeWidth: 1.3,
              radius: 14,
              seed: 10,
              shadow: true,
              doubleStroke: false,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Column(
                  children: [
                    for (var i = 0; i < _wifiNetworks.length; i++)
                      _wifiDropdownItem(
                        context,
                        _wifiNetworks[i],
                        isLast: i == _wifiNetworks.length - 1,
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _wifiDropdownItem(
    BuildContext context,
    WifiNetwork net, {
    required bool isLast,
  }) {
    final tokens = context.tokens;
    final selected = _ssidController.text.trim() == net.ssid;
    return GestureDetector(
      onTap: () {
        _ssidController.text = net.ssid;
        setState(() => _wifiDropdownOpen = false);
        if (!net.is24G) {
          showAppToast(
            context,
            '这个 WiFi 是 5G，设备只支持 2.4G，建议选 2.4G 频段',
            tone: AppToastTone.error,
          );
        }
      },
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? tokens.accentSoft : tokens.card,
          border: isLast
              ? null
              : Border(bottom: BorderSide(color: tokens.line, width: 1)),
        ),
        child: Row(
          children: [
            AppIcon(
              AppIcons.wifi,
              size: 16,
              color: net.is24G ? tokens.accent : tokens.sub,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                net.ssid,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: tokens.fg,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              net.is24G ? '${net.signal}%' : '5G 不兼容',
              style: TextStyle(
                fontSize: 12,
                color: net.is24G ? tokens.sub : tokens.bad,
              ),
            ),
            const SizedBox(width: 8),
            AppIcon(
              selected ? AppIcons.checkCircle : AppIcons.circle,
              size: 18,
              color: selected ? tokens.accent : tokens.line,
            ),
          ],
        ),
      ),
    );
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
              : '正在为 ${widget.deviceId} 更新 WiFi。设备只支持 2.4G WiFi，'
                    '写入后会自动重启并重连；电脑换网后也可以用这里更新服务器地址。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        AppSectionLabel('附近的设备'),
        if (state.scanning)
          const AppCard(
            child: Stack(
              children: [
                Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      CupertinoActivityIndicator(),
                      SizedBox(width: 12),
                      Expanded(child: Text('正在搜索附近的设备…')),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ScanLine(
                    height: 2,
                    vertical: false,
                    duration: Duration(milliseconds: 1600),
                  ),
                ),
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
                  icon: AppIcons.refresh,
                  expand: true,
                  onPressed: () =>
                      notifier.scan(preferId: widget.preferredBleId),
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
              onPressed: busy
                  ? null
                  : () => notifier.scan(preferId: widget.preferredBleId),
              child: const Text('重新扫描'),
            ),
          ),
        AppSectionLabel('家庭 WiFi'),
        Row(
          children: [
            Expanded(
              child: Text(
                '点选或手动输入 WiFi（仅支持 2.4G）',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            TextButton(
              onPressed: _scanningWifi ? null : _scanWifi,
              child: Text(_scanningWifi ? '查找中…' : '刷新'),
            ),
            TextButton(
              onPressed: busy ? null : _loadSavedWifi,
              child: const Text('读取账号保存'),
            ),
          ],
        ),
        if (_scanningWifi)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Stack(
              alignment: Alignment.center,
              children: [
                CupertinoActivityIndicator(),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ScanLine(
                    height: 2,
                    vertical: false,
                    duration: Duration(milliseconds: 1600),
                  ),
                ),
              ],
            ),
          )
        else if (_wifiNetworks.isEmpty && _wifiScanError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _wifiScanError ?? '没找到 WiFi',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else ...[
          _buildWifiDropdown(context),
          const SizedBox(height: 10),
        ],
        AuthGroupCard(
          focused: _ssidFocus.hasFocus || _passwordFocus.hasFocus,
          child: Column(
            children: [
              AuthFieldRow(
                controller: _ssidController,
                focusNode: _ssidFocus,
                icon: AppIcons.wifi,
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
                icon: AppIcons.lock,
                hint: 'WiFi 密码',
                focused: _passwordFocus.hasFocus,
                enabled: !busy,
                obscure: _obscurePassword,
                suffix: GestureDetector(
                  onTap: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: AppIcon(
                      _obscurePassword ? AppIcons.eye : AppIcons.eyeOff,
                      size: 20,
                      color: context.tokens.sub,
                    ),
                  ),
                ),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'WiFi 密码会在写入前加密保存到你的账号；同时把当前后端地址和 MQTT 地址一起写入设备，'
          '所以电脑换 WiFi / IP 变化后也能通过这里重新找到服务器。写入成功后设备会自动重启并连接这个 WiFi。',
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
        .provision(
          ssid: ssid,
          password: _passwordController.text,
          apiBase: ApiConfig.serverBaseUrl,
          mqttUri: ApiConfig.mqttWsUrl,
        );
  }

  Future<void> _finish() async {
    if (_navigated) return;
    _navigated = true;
    if (widget.thenClaim) {
      final repo = ref.read(repositoryProvider);
      // 1) 已绑定到当前账号（之前认领过 / 本机已配对）→ 直接回首页。
      try {
        final devices = await repo.listDevices();
        if (devices.any((d) => d.id == widget.deviceId)) {
          await ref.read(settingsProvider.notifier).completeOnboarding();
          ref.read(bootstrapProvider.notifier).refresh();
          if (!mounted) return;
          context.go(RoutePaths.home);
          return;
        }
      } catch (_) {
        // 查询失败继续走自动绑定
      }
      // 2) 新设备：等它重启联网激活后，自动绑定到当前账号（免认领码）。
      for (var attempt = 0; attempt < 20; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        if (!mounted) return;
        try {
          await repo.claimAuto(widget.deviceId);
          await ref.read(settingsProvider.notifier).completeOnboarding();
          ref.read(bootstrapProvider.notifier).refresh();
          if (!mounted) return;
          showAppToast(context, '设备已绑定到当前账号', tone: AppToastTone.success);
          context.go(RoutePaths.home);
          return;
        } on AppApiException catch (error) {
          // 被其他账号占用（409）或服务端关闭了自动绑定（403）：直接去认领页。
          if (error.statusCode == 409 || error.statusCode == 403) break;
          // 425（还没联网激活）/ 网络未就绪：继续等设备重启联网。
        } catch (_) {
          // 继续重试
        }
      }
      // 3) 兜底：走邮件认领码流程。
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
      leading: AppIcon(
        AppIcons.bluetooth,
        size: 20,
        color: selected ? tokens.accent : tokens.sub,
      ),
      trailing: selected
          ? AppIcon(AppIcons.checkCircle, size: 20, color: tokens.accent)
          : null,
    );
  }
}
