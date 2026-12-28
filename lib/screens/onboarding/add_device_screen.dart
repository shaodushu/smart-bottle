import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/api_config.dart';
import '../../models/async_status.dart';
import '../../models/device.dart';
import '../../providers/camera_provider.dart';
import '../../providers/pairing_provider.dart';
import '../../providers/wifi_provisioning_provider.dart';
import '../../router/route_paths.dart';
import '../../services/ble/wifi_provisioner.dart';
import '../../services/camera/lan_camera_client.dart';
import '../../theme/app_tokens.dart';
import '../../utils/validators.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/sketch/blueprint.dart';
import '../../widgets/sketch/sketch_box.dart';
import '../auth/auth_widgets.dart';

/// 标准接入：扫描附近设备 → 自动识别设备 ID → BLE 配网 → 设备联网激活 → 绑定。
///
/// - 主流程不再手填设备 ID：点选扫描到的蓝牙设备后读取 info 特征。
/// - 新主控板在线时仍保持 BLE 可发现，用于修改 WiFi / 服务器地址；摄像头板也
///   可通过同一配网服务更新 WiFi，但不在 App 里绑定账号。
/// - 局域网 `/status` 查找作为在线水杯直接认领的兜底。
/// - 旧设备仍保留折叠的「手动输入设备 ID / 旧设备绑定码」入口。
class AddDeviceScreen extends ConsumerStatefulWidget {
  const AddDeviceScreen({super.key});

  @override
  ConsumerState<AddDeviceScreen> createState() => _AddDeviceScreenState();
}

/// 已识别的目标设备（BLE info 或局域网 `/status`）。
class _IdentifiedBottle {
  const _IdentifiedBottle({
    required this.identity,
    this.name = '',
    this.bleId,
    this.model = '',
    this.host = '',
    this.fromLan = false,
  });

  final ProvisioningIdentity identity;

  /// 展示名称：优先 info 里的 name，其次 BLE 广播名；局域网发现没有名称。
  final String name;

  /// BLE remoteId，用于 WiFi 配网页自动选中同一台设备；局域网发现为 null。
  final String? bleId;
  final String model;
  final String host;
  final bool fromLan;

  String get deviceId => identity.deviceId;

  /// 独立摄像头只更新 WiFi/服务器地址，不走账号认领/绑定。
  bool get isCamera =>
      identity.model == 'camera-v1' ||
      isProvisioningCameraName(name) ||
      isProvisioningCameraName(identity.name);
}

class _AddDeviceScreenState extends ConsumerState<AddDeviceScreen> {
  late final TextEditingController _deviceIdController;
  late final TextEditingController _bindCodeController;
  late final FocusNode _deviceIdFocus;
  late final FocusNode _bindCodeFocus;
  bool _showLegacy = false;

  final List<ProvisioningDevice> _nearby = [];
  bool _scanning = false;
  bool _bleScanned = false;
  String? _scanError;
  String? _identifyingId;
  String? _identifyError;

  final List<LanBottleMatch> _lanBottles = [];
  bool _lanScanning = false;
  bool _lanScanned = false;
  String? _lanError;

  _IdentifiedBottle? _identified;

  @override
  void initState() {
    super.initState();
    final presetId = ApiConfig.presetDeviceId.trim();
    _deviceIdController = TextEditingController(text: presetId)
      ..addListener(_onManualChanged);
    _bindCodeController = TextEditingController(text: ApiConfig.bindCode);
    _deviceIdFocus = FocusNode()..addListener(_syncFocus);
    _bindCodeFocus = FocusNode()..addListener(_syncFocus);
    // 开发用预设设备 ID 时直接展开手动兜底；正常流程不预填、也不自动扫描 BLE。
    _showLegacy = presetId.isNotEmpty;
  }

  void _syncFocus() {
    if (mounted) setState(() {});
  }

  void _onManualChanged() {
    // 手动兜底里的设备 ID 会影响主按钮是否可用。
    if (!mounted || !_showLegacy) return;
    // 手动改了 ID 就以手动输入为准：清掉之前的识别结果，避免卡片与按钮目标不一致。
    if (_identified != null && _deviceIdController.text.trim().isNotEmpty) {
      _identified = null;
    }
    setState(() {});
  }

  bool get _bindGroupFocused =>
      _deviceIdFocus.hasFocus || _bindCodeFocus.hasFocus;

  @override
  void dispose() {
    _deviceIdController.dispose();
    _bindCodeController.dispose();
    _deviceIdFocus.dispose();
    _bindCodeFocus.dispose();
    super.dispose();
  }

  /// 主按钮使用的设备：有扫描/局域网识别结果时以识别结果为准；没有识别结果时
  /// 才回退到折叠的手动输入（旧设备/开发预设）。手动改 ID 会清掉旧识别结果，
  /// 见 [_onManualChanged]。
  _IdentifiedBottle? get _target {
    if (_identified != null) return _identified;
    if (_showLegacy) {
      final manualText = _deviceIdController.text.trim();
      if (manualText.isNotEmpty) {
        final manualId = normalizeDeviceId(manualText);
        if (manualId == null) return null;
        return _IdentifiedBottle(
          identity: ProvisioningIdentity(deviceId: manualId),
        );
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final pairing = ref.watch(pairingProvider);
    final connecting = pairing is ProvisioningConnecting;
    final failure = pairing is ProvisioningFailure ? pairing : null;
    final identifying = _identifyingId != null;
    final busy = _scanning || identifying || _lanScanning || connecting;
    final target = _target;
    final fromLan = target?.fromLan == true;
    final isCameraTarget = target?.isCamera == true;

    return AppPageScaffold(
      title: '添加设备',
      children: [
        ExcludeSemantics(child: _OnboardingHero()),
        const SizedBox(height: 14),
        Text(
          '点「扫描附近设备」并点选你的水杯或独立摄像头，App 会自动读出设备 ID。'
          '主控板在线时也会保持蓝牙可发现，可随时修改 WiFi / 服务器地址；'
          '摄像头不在 App 绑定账号，只在这里更新它的 WiFi。在线水杯也可以用'
          '「设备已联网？在局域网查找」直接认领。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 6),
        const AppSectionLabel('附近设备'),
        AppButton(
          label: _scanning ? '正在扫描附近的设备…' : '扫描附近设备',
          icon: AppIcons.bluetooth,
          variant: AppButtonVariant.soft,
          loading: _scanning,
          expand: true,
          onPressed: busy ? null : _scanNearby,
        ),
        if (_scanError != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AuthErrorBox(message: _scanError!),
          ),
        ],
        if (_nearby.isNotEmpty) ...[
          const SizedBox(height: 10),
          AppList(
            children: [
              for (var i = 0; i < _nearby.length; i++)
                _NearbyRow(
                  device: _nearby[i],
                  identifying: _identifyingId == _nearby[i].id,
                  enabled: !busy,
                  isLast: i == _nearby.length - 1,
                  onTap: () => _identifyDevice(_nearby[i]),
                ),
            ],
          ),
        ] else if (_bleScanned && !_scanning && _scanError == null) ...[
          const SizedBox(height: 8),
          Text(
            '没找到附近的蓝牙设备。确认设备已上电并靠近手机；在线水杯也可以用下面的局域网查找。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        if (_identifyError != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AuthErrorBox(message: _identifyError!),
          ),
        ],
        const SizedBox(height: 8),
        AppButton(
          label: _lanScanning ? '正在查找局域网设备…' : '设备已联网？在局域网查找',
          icon: AppIcons.wifi,
          variant: AppButtonVariant.ghost,
          loading: _lanScanning,
          expand: true,
          onPressed: busy ? null : _scanLan,
        ),
        if (_lanError != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AuthErrorBox(message: _lanError!),
          ),
        ],
        if (_lanBottles.isNotEmpty) ...[
          const SizedBox(height: 10),
          AppList(
            children: [
              for (var i = 0; i < _lanBottles.length; i++)
                _LanBottleRow(
                  bottle: _lanBottles[i],
                  enabled: !busy,
                  isLast: i == _lanBottles.length - 1,
                  onTap: () => _selectLanBottle(_lanBottles[i]),
                ),
            ],
          ),
        ] else if (_lanScanned && !_lanScanning && _lanError == null) ...[
          const SizedBox(height: 8),
          Text(
            '没在局域网里找到已联网的水杯。请确认手机和设备连在同一个 WiFi，'
            '或回到上面用蓝牙扫描。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        if (_identified != null) ...[
          const SizedBox(height: 12),
          _IdentifiedCard(target: _identified!),
        ],
        if (failure != null) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AuthErrorBox(message: failure.displayMessage),
          ),
        ],
        const SizedBox(height: 14),
        if (!fromLan) ...[
          AppButton(
            label: isCameraTarget ? '下一步：修改摄像头 WiFi' : '下一步：连接设备 WiFi',
            icon: AppIcons.wifi,
            expand: true,
            onPressed: busy || target == null ? null : _goWifi,
          ),
          const SizedBox(height: 8),
        ],
        if (!isCameraTarget)
          AppButton(
            label: '设备已联网，直接认领',
            variant: fromLan ? AppButtonVariant.primary : AppButtonVariant.soft,
            expand: true,
            onPressed: busy || target == null ? null : _goClaim,
          )
        else
          Text(
            '这是独立摄像头板：这里只更新它的 WiFi 和服务器地址，不绑定账号；'
            '摄像头与主设备的关联仍在管理后台完成。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (target == null) ...[
          const SizedBox(height: 8),
          Text(
            '先点「扫描附近设备」并点选你的水杯（或展开下方的手动输入）后，才能继续下一步。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: busy
                ? null
                : () => setState(() => _showLegacy = !_showLegacy),
            child: Text(_showLegacy ? '收起手动输入 / 旧设备绑定码' : '手动输入设备 ID / 旧设备绑定码'),
          ),
        ),
        if (_showLegacy) ...[
          AuthGroupCard(
            focused: _bindGroupFocused,
            child: Column(
              children: [
                AuthFieldRow(
                  controller: _deviceIdController,
                  focusNode: _deviceIdFocus,
                  icon: AppIcons.rectangleStack,
                  hint: '设备 ID，例如 bottle-0001',
                  focused: _deviceIdFocus.hasFocus,
                  enabled: !connecting,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _deviceIdFocus.unfocus(),
                ),
                const AuthGroupDivider(),
                AuthFieldRow(
                  controller: _bindCodeController,
                  focusNode: _bindCodeFocus,
                  icon: AppIcons.lock,
                  hint: '旧设备绑定码（仅旧设备需要）',
                  focused: _bindCodeFocus.hasFocus,
                  enabled: !connecting,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _bindLegacy(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '旧设备仍可手动填写设备 ID 和绑定码；新设备请直接用上方扫描识别。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
          AppButton(
            label: connecting ? '正在绑定…' : '用绑定码绑定',
            loading: connecting,
            expand: true,
            onPressed: connecting ? null : _bindLegacy,
          ),
        ],
        const SizedBox(height: 12),
        Text(
          '设备联网后如果暂时收不到认领码，等 20–30 秒再试；'
          '设备没联网时可以回到上一步重新配网。',
          style: TextStyle(fontSize: 13, height: 1.6, color: tokens.sub),
        ),
      ],
    );
  }

  Future<void> _scanNearby() async {
    if (_scanning || _identifyingId != null || _lanScanning) return;
    setState(() {
      _scanning = true;
      _bleScanned = false;
      _scanError = null;
      _identifyError = null;
      _nearby.clear();
    });
    try {
      final devices = await ref.read(wifiProvisionerProvider).scan();
      if (!mounted) return;
      setState(() {
        // 水杯和独立摄像头共用配网服务；摄像头由识别结果决定只改 WiFi。
        _nearby.addAll(devices);
        _bleScanned = true;
      });
    } on WifiProvisionException catch (error) {
      if (!mounted) return;
      setState(() {
        _scanError = error.message;
        _bleScanned = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _scanError = '搜索设备失败，请重试';
        _bleScanned = true;
      });
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _identifyDevice(ProvisioningDevice device) async {
    if (_scanning || _identifyingId != null || _lanScanning) return;
    setState(() {
      _identifyingId = device.id;
      _identifyError = null;
    });
    try {
      final identity = await ref.read(wifiProvisionerProvider).identify(device);
      if (!mounted) return;
      setState(() {
        // 识别完成即收起候选列表，让识别结果和下一步按钮紧挨着显示。
        _identified = _IdentifiedBottle(
          identity: identity,
          name: identity.name.isNotEmpty ? identity.name : device.name,
          bleId: device.id,
          model: identity.model,
        );
        _nearby.clear();
        _bleScanned = false;
        _lanBottles.clear();
        _lanScanned = false;
        _scanError = null;
        _lanError = null;
        _identifyError = null;
      });
    } on WifiProvisionException catch (error) {
      if (!mounted) return;
      setState(() => _identifyError = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _identifyError = '读取设备身份失败，请靠近设备后重试');
    } finally {
      if (mounted) setState(() => _identifyingId = null);
    }
  }

  Future<void> _scanLan() async {
    if (_scanning || _identifyingId != null || _lanScanning) return;
    setState(() {
      _lanScanning = true;
      _lanScanned = false;
      _lanError = null;
      _identifyError = null;
      _lanBottles.clear();
    });
    try {
      final bottles = await ref
          .read(lanCameraClientProvider)
          .discoverBottlesOnLan();
      if (!mounted) return;
      setState(() {
        _lanBottles.addAll(bottles);
        _lanScanned = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _lanError = '局域网查找失败，请确认手机已连上 WiFi 后重试';
        _lanScanned = true;
      });
    } finally {
      if (mounted) setState(() => _lanScanning = false);
    }
  }

  void _selectLanBottle(LanBottleMatch bottle) {
    setState(() {
      // 局域网能应答说明设备在线，state 按已联网处理（显示「已联网」）。
      _identified = _IdentifiedBottle(
        identity: ProvisioningIdentity(
          deviceId: bottle.deviceId,
          fwVersion: bottle.fwVersion,
          state: 'sta',
        ),
        model: bottle.model,
        host: bottle.host,
        fromLan: true,
      );
      _nearby.clear();
      _bleScanned = false;
      _lanBottles.clear();
      _lanScanned = false;
      _scanError = null;
      _lanError = null;
      _identifyError = null;
    });
  }

  String _wifiLocation({
    required String deviceId,
    String? bleId,
    bool thenClaim = true,
  }) {
    final query = <String>[
      'device=${Uri.encodeQueryComponent(deviceId)}',
      if (thenClaim) 'then=claim',
      if (bleId != null && bleId.isNotEmpty)
        'ble=${Uri.encodeQueryComponent(bleId)}',
    ].join('&');
    return '${RoutePaths.wifiSetup}?$query';
  }

  String _claimLocation(String deviceId) =>
      '${RoutePaths.claimDevice}?device=${Uri.encodeQueryComponent(deviceId)}';

  void _goWifi() {
    FocusScope.of(context).unfocus();
    final target = _target;
    if (target == null) {
      showAppToast(context, '先扫描并点选附近的设备', tone: AppToastTone.error);
      return;
    }
    if (target.fromLan) {
      showAppToast(
        context,
        '这是局域网找到的设备，只能直接认领；要修改 WiFi 请用「扫描附近设备」通过蓝牙找到它',
        tone: AppToastTone.error,
      );
      return;
    }
    context.go(
      _wifiLocation(
        deviceId: target.deviceId,
        bleId: target.bleId,
        thenClaim: !target.isCamera,
      ),
    );
  }

  void _goClaim() {
    FocusScope.of(context).unfocus();
    final target = _target;
    if (target == null) {
      showAppToast(context, '先扫描并点选附近的设备', tone: AppToastTone.error);
      return;
    }
    if (target.isCamera) {
      showAppToast(context, '独立摄像头不绑定账号，请用上面的「修改摄像头 WiFi」', tone: AppToastTone.error);
      return;
    }
    context.go(_claimLocation(target.deviceId));
  }

  Future<void> _bindLegacy() async {
    FocusScope.of(context).unfocus();
    final id = normalizeDeviceId(_deviceIdController.text);
    if (id == null) {
      showAppToast(context, deviceIdFormatHint, tone: AppToastTone.error);
      return;
    }
    final code = _bindCodeController.text.trim();
    if (code.isEmpty) {
      showAppToast(context, '请填写旧设备绑定码', tone: AppToastTone.error);
      return;
    }
    final device = Device(
      id: id,
      name: id,
      online: false,
      weightG: 0,
      lastHeartbeatLabel: '—',
      signal: '—',
      calibrationErrorG: 0,
      ssid: '',
      paired: false,
    );
    final bound = await ref
        .read(pairingProvider.notifier)
        .bindDraft(device, bindCode: code);
    if (!mounted || !bound) return;
    final identified = _identified;
    final bleId = identified != null && identified.deviceId == id
        ? identified.bleId
        : null;
    context.go(_wifiLocation(deviceId: id, bleId: bleId, thenClaim: false));
  }
}

/// 附近 BLE 设备行：点选即读取 info 特征自动识别。
class _NearbyRow extends StatelessWidget {
  const _NearbyRow({
    required this.device,
    required this.identifying,
    required this.enabled,
    required this.isLast,
    required this.onTap,
  });

  final ProvisioningDevice device;
  final bool identifying;
  final bool enabled;
  final bool isLast;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AppListRow(
      title: device.name,
      subtitle: identifying ? '正在读取设备身份…' : '信号 ${device.rssi} dBm · 点选自动识别',
      isLast: isLast,
      onTap: enabled ? onTap : null,
      leading: AppIcon(
        AppIcons.bluetooth,
        size: 20,
        color: identifying ? tokens.accent : tokens.sub,
      ),
      trailing: identifying
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CupertinoActivityIndicator(),
            )
          : AppIcon(AppIcons.chevronRight, size: 17, color: tokens.sub),
    );
  }
}

/// 局域网发现到的在线水杯行（device_id / 型号 / 固件 / IP）。
class _LanBottleRow extends StatelessWidget {
  const _LanBottleRow({
    required this.bottle,
    required this.enabled,
    required this.isLast,
    required this.onTap,
  });

  final LanBottleMatch bottle;
  final bool enabled;
  final bool isLast;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final parts = <String>[
      '在线',
      if (hardwareModelLabel(bottle.model).isNotEmpty)
        hardwareModelLabel(bottle.model),
      if (bottle.fwVersion.isNotEmpty)
        '固件 ${firmwareVersionLabel(bottle.fwVersion)}',
      'IP ${bottle.host}',
    ];
    return AppListRow(
      title: bottle.deviceId,
      subtitle: parts.join(' · '),
      isLast: isLast,
      onTap: enabled ? onTap : null,
      leading: AppIcon(AppIcons.wifi, size: 20, color: tokens.sub),
      trailing: AppIcon(AppIcons.chevronRight, size: 17, color: tokens.sub),
    );
  }
}

/// 识别成功卡片：突出设备 ID，并展示名称 / 固件 / 是否已联网。
class _IdentifiedCard extends StatelessWidget {
  const _IdentifiedCard({required this.target});

  final _IdentifiedBottle target;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final identity = target.identity;
    final info = <String>[
      if (target.name.isNotEmpty) target.name,
      if (hardwareModelLabel(target.model).isNotEmpty)
        hardwareModelLabel(target.model),
      if (identity.fwVersion.isNotEmpty)
        '固件 ${firmwareVersionLabel(identity.fwVersion)}',
      if (target.fromLan && target.host.isNotEmpty) 'IP ${target.host}',
    ];
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIcon(AppIcons.checkCircle, size: 18, color: tokens.good),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '已识别设备',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (identity.isOnline)
                const AppChip(label: '已联网', tone: AppChipTone.good),
            ],
          ),
          const SizedBox(height: 10),
          Text('设备 ID', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 2),
          Text(
            identity.deviceId,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: tokens.fg,
            ),
          ),
          if (info.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              info.join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (identity.isOnline) ...[
            const SizedBox(height: 6),
            Text(
              target.fromLan
                  ? '设备已联网，蓝牙广播已关闭；请直接点「设备已联网，直接认领」。'
                  : '设备已经联网，可直接点「设备已联网，直接认领」；需要换 WiFi 也可以继续下一步。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// 添加设备页顶部插图卡：hero_onboarding（手账 × 科技融合）+ HUD 角标。
class _OnboardingHero extends StatelessWidget {
  const _OnboardingHero();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SketchBox(
      fill: tokens.card,
      stroke: tokens.fg.withValues(alpha: 0.5),
      strokeWidth: 1.1,
      radius: 18,
      seed: 21,
      shadow: true,
      doubleStroke: false,
      padding: const EdgeInsets.all(6),
      child: TechHud(
        inset: 0,
        arm: 12,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Image.asset(
              'assets/art/illustrations/hero_onboarding.png',
              fit: BoxFit.cover,
            ),
          ),
        ),
      ),
    );
  }
}
