import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/async_status.dart';
import '../../models/device.dart';
import '../../providers/auth_provider.dart';
import '../../providers/dependency_providers.dart';
import '../../providers/pairing_provider.dart';
import '../../router/route_paths.dart';
import '../../services/api/app_api_client.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/sketch/blueprint.dart';
import '../auth/auth_widgets.dart';

/// 设备联网激活后：申请邮件认领码 → 输入 6 位码 → 绑定到当前账号。
class ClaimDeviceScreen extends ConsumerStatefulWidget {
  const ClaimDeviceScreen({super.key, required this.deviceId});

  final String deviceId;

  @override
  ConsumerState<ClaimDeviceScreen> createState() => _ClaimDeviceScreenState();
}

class _ClaimDeviceScreenState extends ConsumerState<ClaimDeviceScreen> {
  late final TextEditingController _codeController;
  late final FocusNode _codeFocus;
  bool _sending = false;
  bool _sent = false;
  String? _notice;
  String? _error;

  @override
  void initState() {
    super.initState();
    _codeController = TextEditingController();
    _codeFocus = FocusNode()..addListener(_syncFocus);
  }

  void _syncFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _codeController.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final pairing = ref.watch(pairingProvider);
    final binding = pairing is ProvisioningConnecting;
    final failure = pairing is ProvisioningFailure ? pairing : null;
    final email = ref.watch(authProvider).user?.email ?? '账号邮箱';

    return AppPageScaffold(
      title: '认领设备',
      children: [
        TechHud(
          inset: 3,
          arm: 10,
          pulse: true,
          child: Text(
            '正在认领 ${widget.deviceId}。请确认设备已上电并连上 WiFi；'
            '联网后它会上报一次激活状态，然后才能申请认领码。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        const SizedBox(height: 14),
        AppSectionLabel('第一步 · 发到邮箱'),
        if (!_sent)
          AppButton(
            label: _sending ? '正在发送…' : '发送认领码到 $email',
            icon: AppIcons.mail,
            loading: _sending,
            expand: true,
            onPressed: _sending ? null : _sendCode,
          )
        else ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              _notice ?? '认领码已发送到 $email，10 分钟内有效。',
              style: TextStyle(fontSize: 13, height: 1.6, color: tokens.sub),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _sending || binding ? null : _sendCode,
              child: const Text('没收到？重新发送'),
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AuthErrorBox(message: _error!),
          ),
        ],
        if (_sent) ...[
          const SizedBox(height: 10),
          AppSectionLabel('第二步 · 输入认领码'),
          AuthGroupCard(
            focused: _codeFocus.hasFocus,
            child: AuthFieldRow(
              controller: _codeController,
              focusNode: _codeFocus,
              icon: AppIcons.number,
              hint: '6 位认领码',
              focused: _codeFocus.hasFocus,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _bind(),
            ),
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
            label: binding ? '正在绑定…' : '确认认领并绑定',
            loading: binding,
            expand: true,
            onPressed: binding ? null : _bind,
          ),
        ],
        const SizedBox(height: 10),
        Center(
          child: TextButton(
            onPressed: binding
                ? null
                : () => context.go(
                    '${RoutePaths.wifiSetup}'
                    '?device=${Uri.encodeQueryComponent(widget.deviceId)}'
                    '&then=claim',
                  ),
            child: const Text('设备还没联网？重新配网'),
          ),
        ),
        Center(
          child: TextButton(
            onPressed: binding ? null : () => context.go(RoutePaths.home),
            child: const Text('跳过，稍后认领'),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '认领码只用于确认设备归属，10 分钟内有效且只能使用一次；'
          '它不会存到设备上，也不是设备密码。',
          style: TextStyle(fontSize: 13, height: 1.6, color: tokens.sub),
        ),
      ],
    );
  }

  Future<void> _sendCode() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final message = await ref
          .read(repositoryProvider)
          .requestClaimCode(widget.deviceId);
      if (!mounted) return;
      setState(() {
        _sent = true;
        _notice = message;
      });
      showAppToast(context, '认领码已发送，请查收邮箱', tone: AppToastTone.success);
      _codeFocus.requestFocus();
    } on AppApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.statusCode == 404
            ? '设备还没有联网激活。等 20–30 秒后重试；一直失败请重新配网。'
            : error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '发送失败，检查网络后重试');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _bind() async {
    FocusScope.of(context).unfocus();
    final code = _codeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      showAppToast(context, '请输入邮箱里的 6 位认领码', tone: AppToastTone.error);
      return;
    }
    final device = Device(
      id: widget.deviceId,
      name: widget.deviceId,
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
    showAppToast(context, '设备已绑定到你的账号', tone: AppToastTone.success);
    context.go(RoutePaths.home);
  }
}
