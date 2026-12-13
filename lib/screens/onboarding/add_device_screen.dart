import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/api_config.dart';
import '../../models/async_status.dart';
import '../../models/device.dart';
import '../../providers/bootstrap_provider.dart';
import '../../providers/pairing_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_toast.dart';
import '../auth/auth_widgets.dart';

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

    ref.listen(pairingProvider, (previous, next) {
      if (next is ProvisioningSuccess && mounted) {
        ref.read(bootstrapProvider.notifier).refresh();
        showAppToast(context, '设备已连接', tone: AppToastTone.success);
        context.go(RoutePaths.home);
      }
    });

    return AppPageScaffold(
      title: '添加设备',
      children: [
        Text(
          '设备 ID 和绑定码都在设备页/包装上；也可以在管理端设备详情里查看或轮换。'
          '绑定成功后旧绑定码立即失效。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        AuthGroupCard(
          focused: _bindGroupFocused,
          child: Column(
            children: [
              AuthFieldRow(
                controller: _deviceIdController,
                focusNode: _deviceIdFocus,
                icon: CupertinoIcons.rectangle_stack,
                hint: '设备 ID，例如 sim-dock-01',
                focused: _deviceIdFocus.hasFocus,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _bindCodeFocus.requestFocus(),
              ),
              const AuthGroupDivider(),
              AuthFieldRow(
                controller: _bindCodeController,
                focusNode: _bindCodeFocus,
                icon: CupertinoIcons.lock,
                hint: '绑定码',
                focused: _bindCodeFocus.hasFocus,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _bindManual(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '绑定码只用于确认设备归属，不会存到设备上；设备已被其他账号绑定时需先在管理端解绑。',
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
          label: connecting ? '正在绑定…' : '绑定到我的账号',
          loading: connecting,
          expand: true,
          onPressed: connecting ? null : _bindManual,
        ),
        const SizedBox(height: 12),
        Text(
          '还没有设备？先给设备上电，再在管理端登记设备并获取绑定码。',
          style: TextStyle(fontSize: 13, height: 1.6, color: tokens.sub),
        ),
      ],
    );
  }

  Future<void> _bindManual() async {
    FocusScope.of(context).unfocus();
    final id = _deviceIdController.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{2,63}$').hasMatch(id)) {
      showAppToast(
        context,
        '设备 ID 需为 3–64 位小写字母、数字、下划线或中划线',
        tone: AppToastTone.error,
      );
      return;
    }
    final code = _bindCodeController.text.trim();
    if (code.isEmpty) {
      showAppToast(context, '请填写绑定码', tone: AppToastTone.error);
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
    await ref
        .read(pairingProvider.notifier)
        .bindExisting(device, bindCode: code);
  }
}
