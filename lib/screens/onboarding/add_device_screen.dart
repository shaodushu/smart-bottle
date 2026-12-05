import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/async_status.dart';
import '../../providers/pairing_provider.dart';
import '../../providers/settings_provider.dart';
import '../../router/route_paths.dart';
import '../../services/provisioning/provisioning_client.dart';
import '../../theme/app_tokens.dart';
import '../../utils/validators.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_toast.dart';

class AddDeviceScreen extends ConsumerStatefulWidget {
  const AddDeviceScreen({super.key});

  @override
  ConsumerState<AddDeviceScreen> createState() => _AddDeviceScreenState();
}

class _AddDeviceScreenState extends ConsumerState<AddDeviceScreen> {
  late final TextEditingController _ssidController;
  late final TextEditingController _passwordController;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _ssidController = TextEditingController(text: 'WangHome');
    _passwordController = TextEditingController();
  }

  @override
  void dispose() {
    _ssidController.dispose();
    _passwordController.dispose();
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
        showAppToast(context, '设备已连接');
        context.go(RoutePaths.home);
      }
    });

    return PageScaffold(
      title: '添加设备',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          _Steps(active: failure != null ? 1 : (connecting ? 2 : 0)),
          const SizedBox(height: 14),
          AppCard(
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: tokens.accentSoft,
                    borderRadius: tokens.isMinimal
                        ? BorderRadius.zero
                        : BorderRadius.circular(16),
                  ),
                  child: Icon(
                    Icons.local_drink_outlined,
                    size: 28,
                    color: tokens.accent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '托盘 demo-01',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '附近 · 还没连接',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const AppChip(label: '信号强', tone: AppChipTone.good),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Text(
              '长按重置键 3 秒，指示灯慢闪后再配网。只支持 2.4G Wi-Fi；'
              '手机先连设备热点 SmartBottle-demo01，再回来填家里 Wi-Fi。',
              style: TextStyle(fontSize: 12.5, height: 1.6, color: tokens.fg),
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('家里 Wi-Fi', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 10),
                TextField(
                  controller: _ssidController,
                  style: TextStyle(fontSize: 14, color: tokens.fg),
                  textInputAction: TextInputAction.next,
                  decoration: _decoration(context, 'Wi-Fi 名称'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _passwordController,
                  obscureText: _obscure,
                  style: TextStyle(fontSize: 14, color: tokens.fg),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _connect(),
                  decoration: _decoration(context, 'Wi-Fi 密码').copyWith(
                    suffixIcon: GestureDetector(
                      onTap: () => setState(() => _obscure = !_obscure),
                      child: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 19,
                        color: tokens.sub,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '只支持 2.4G Wi-Fi，5G 那一路连不上。密码只用于本次配网，不保存。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (failure != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.isMinimal ? Colors.white : tokens.badBg,
                borderRadius: tokens.isMinimal
                    ? BorderRadius.zero
                    : BorderRadius.circular(12),
                border: tokens.isMinimal ? Border.all(color: tokens.bad) : null,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline, size: 18, color: tokens.bad),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      failure.displayMessage,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: tokens.bad,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          AppButton(
            label: failure != null ? '重试连接' : (connecting ? '正在连接…' : '连接设备'),
            loading: connecting,
            onPressed: connecting ? null : _connect,
            expand: true,
          ),
          if (failure != null) ...[
            const SizedBox(height: 8),
            AppButton(
              label: '让设备重新进入配网',
              variant: AppButtonVariant.ghost,
              onPressed: () {
                ref.read(pairingProvider.notifier).reenterPairing();
                showAppToast(context, '让指示灯慢闪，再重新连接');
              },
              expand: true,
            ),
          ],
          const SizedBox(height: 10),
          Center(
            child: GestureDetector(
              onTap: _skip,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  '跳过，先看演示数据',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.sub,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _decoration(BuildContext context, String label) {
    final tokens = context.tokens;
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(fontSize: 13, color: tokens.sub),
      isDense: true,
      filled: true,
      fillColor: tokens.isMinimal ? Colors.white : tokens.grayBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      enabledBorder: OutlineInputBorder(
        borderRadius: tokens.isMinimal
            ? BorderRadius.zero
            : BorderRadius.circular(10),
        borderSide: BorderSide(color: tokens.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: tokens.isMinimal
            ? BorderRadius.zero
            : BorderRadius.circular(10),
        borderSide: BorderSide(color: tokens.accent),
      ),
    );
  }

  Future<void> _connect() async {
    FocusScope.of(context).unfocus();
    final ssid = _ssidController.text.trim();
    final password = _passwordController.text;
    final ssidError = validateSsid(ssid);
    if (ssidError != null) {
      showAppToast(context, ssidError);
      return;
    }
    final passwordError = validateWifiPassword(password);
    if (passwordError != null) {
      showAppToast(context, passwordError);
      return;
    }
    await ref
        .read(pairingProvider.notifier)
        .connect(WifiCredentials(ssid: ssid, password: password));
  }

  Future<void> _skip() async {
    await ref.read(settingsProvider.notifier).completeOnboarding();
    if (mounted) context.go(RoutePaths.home);
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.active});

  final int active;

  static const _labels = ['选设备', '家里 Wi-Fi', '连接'];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Row(
      children: List.generate(_labels.length, (index) {
        final selected = index <= active;
        return Expanded(
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? tokens.accent : tokens.grayBg,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: selected ? tokens.accentInk : tokens.sub,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  _labels[index],
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: selected ? tokens.fg : tokens.sub,
                  ),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}
