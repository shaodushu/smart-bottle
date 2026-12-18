import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/api_config.dart';
import '../../models/async_status.dart';
import '../../models/device.dart';
import '../../providers/pairing_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/sketch/blueprint.dart';
import '../../widgets/sketch/sketch_box.dart';
import '../auth/auth_widgets.dart';

/// 标准接入：输入设备 ID → BLE 配网 → 设备联网激活 → 邮件认领码绑定。
///
/// 旧设备仍保留“绑定码”路径；新设备不再随包装发放认领码。
class AddDeviceScreen extends ConsumerStatefulWidget {
  const AddDeviceScreen({super.key});

  @override
  ConsumerState<AddDeviceScreen> createState() => _AddDeviceScreenState();
}

class _AddDeviceScreenState extends ConsumerState<AddDeviceScreen> {
  late final TextEditingController _deviceIdController;
  late final TextEditingController _bindCodeController;
  late final FocusNode _deviceIdFocus;
  late final FocusNode _bindCodeFocus;
  bool _showLegacy = false;

  @override
  void initState() {
    super.initState();
    _deviceIdController = TextEditingController(text: ApiConfig.presetDeviceId);
    _bindCodeController = TextEditingController(text: ApiConfig.bindCode);
    _deviceIdFocus = FocusNode()..addListener(_syncFocus);
    _bindCodeFocus = FocusNode()..addListener(_syncFocus);
  }

  void _syncFocus() {
    if (mounted) setState(() {});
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

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final pairing = ref.watch(pairingProvider);
    final connecting = pairing is ProvisioningConnecting;
    final failure = pairing is ProvisioningFailure ? pairing : null;

    return AppPageScaffold(
      title: '添加设备',
      children: [
        ExcludeSemantics(child: _OnboardingHero()),
        const SizedBox(height: 14),
        Text(
          '新设备上电后会通过蓝牙广播。先填入设备 ID 或扫描包装上的 SN，'
          '下一步把家里的 2.4G WiFi 写进设备；设备联网后，我们会把一次性认领码'
          '发到你的账号邮箱，再完成绑定。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        AuthGroupCard(
          focused: _bindGroupFocused && !_showLegacy,
          child: AuthFieldRow(
            controller: _deviceIdController,
            focusNode: _deviceIdFocus,
            icon: AppIcons.rectangleStack,
            hint: '设备 ID，例如 cam-0001',
            focused: _deviceIdFocus.hasFocus,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _goWifi(),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '设备 ID 印在机身或包装上；它只用于识别设备，不含密钥。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (failure != null) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AuthErrorBox(message: failure.displayMessage),
          ),
        ],
        const SizedBox(height: 14),
        AppButton(
          label: '下一步：连接设备 WiFi',
          icon: AppIcons.wifi,
          expand: true,
          onPressed: connecting ? null : _goWifi,
        ),
        const SizedBox(height: 8),
        AppButton(
          label: '设备已联网，直接认领',
          variant: AppButtonVariant.soft,
          expand: true,
          onPressed: connecting ? null : _goClaim,
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: connecting
                ? null
                : () => setState(() => _showLegacy = !_showLegacy),
            child: Text(_showLegacy ? '收起旧设备绑定码' : '旧设备：用绑定码绑定'),
          ),
        ),
        if (_showLegacy) ...[
          AuthGroupCard(
            focused: _bindGroupFocused,
            child: AuthFieldRow(
              controller: _bindCodeController,
              focusNode: _bindCodeFocus,
              icon: AppIcons.lock,
              hint: '旧设备绑定码',
              focused: _bindCodeFocus.hasFocus,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _bindLegacy(),
            ),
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

  String? _validatedId() {
    final id = _deviceIdController.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{2,63}$').hasMatch(id)) {
      showAppToast(
        context,
        '设备 ID 需为 3–64 位小写字母、数字、下划线或中划线',
        tone: AppToastTone.error,
      );
      return null;
    }
    return id;
  }

  void _goWifi() {
    FocusScope.of(context).unfocus();
    final id = _validatedId();
    if (id == null) return;
    context.go(
      '${RoutePaths.wifiSetup}?device=${Uri.encodeQueryComponent(id)}&then=claim',
    );
  }

  void _goClaim() {
    FocusScope.of(context).unfocus();
    final id = _validatedId();
    if (id == null) return;
    context.go(
      '${RoutePaths.claimDevice}?device=${Uri.encodeQueryComponent(id)}',
    );
  }

  Future<void> _bindLegacy() async {
    FocusScope.of(context).unfocus();
    final id = _validatedId();
    if (id == null) return;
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
    context.go(
      '${RoutePaths.wifiSetup}?device=${Uri.encodeQueryComponent(id)}',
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
