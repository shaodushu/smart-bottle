import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/api_config.dart';
import '../../models/async_status.dart';
import '../../models/device.dart';
import '../../models/device_option.dart';
import '../../providers/bootstrap_provider.dart';
import '../../providers/dependency_providers.dart';
import '../../providers/pairing_provider.dart';
import '../../providers/settings_provider.dart';
import '../../router/route_paths.dart';
import '../../services/provisioning/provisioning_client.dart';
import '../../theme/app_tokens.dart';
import '../../utils/validators.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_list.dart';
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
  late final TextEditingController _deviceIdController;
  bool _obscure = true;
  bool _loadingOptions = false;
  String? _optionsError;
  List<DeviceOption> _options = const [];

  @override
  void initState() {
    super.initState();
    _ssidController = TextEditingController(text: 'WangHome');
    _passwordController = TextEditingController();
    _deviceIdController = TextEditingController();
    if (!ApiConfig.useMock) {
      _loadOptions();
    }
  }

  @override
  void dispose() {
    _ssidController.dispose();
    _passwordController.dispose();
    _deviceIdController.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loadingOptions = true;
      _optionsError = null;
    });
    try {
      final options = await ref.read(repositoryProvider).listDevices();
      if (!mounted) return;
      setState(() {
        _options = options;
        _loadingOptions = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingOptions = false;
        _optionsError = error.toString();
      });
    }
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
        showAppToast(context, '设备已连接');
        context.go(RoutePaths.home);
      }
    });

    if (!ApiConfig.useMock) {
      return _buildServerPicker(context, pairing, tokens);
    }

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

  Widget _buildServerPicker(
    BuildContext context,
    ProvisioningState pairing,
    AppTokens tokens,
  ) {
    final connecting = pairing is ProvisioningConnecting;
    final failure = pairing is ProvisioningFailure ? pairing : null;
    return PageScaffold(
      title: '添加设备',
      actions: [
        IconButton(
          onPressed: _loadingOptions ? null : _loadOptions,
          icon: const Icon(Icons.refresh),
          tooltip: '刷新设备',
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          Text(
            '从服务器选择设备',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            '虚拟硬件或真机上线后，会出现在这里。也可以直接输入设备 ID。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          if (_loadingOptions)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_optionsError != null)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '设备列表加载失败',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _optionsError!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  AppButton(
                    label: '重试',
                    variant: AppButtonVariant.ghost,
                    onPressed: _loadOptions,
                  ),
                ],
              ),
            )
          else if (_options.isEmpty)
            AppCard(
              child: Text(
                '还没有设备。先启动虚拟硬件（lab.sh sim dock --demo-events），再刷新。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            AppList(
              children: [
                for (var index = 0; index < _options.length; index++)
                  AppListRow(
                    title: _options[index].name.isEmpty
                        ? _options[index].id
                        : _options[index].name,
                    subtitle:
                        '${_options[index].id} · ${_options[index].modelLabel}'
                        '${_options[index].lastSeenLabel.isEmpty ? '' : ' · ${_options[index].lastSeenLabel}'}',
                    trailing: AppChip(
                      label: _options[index].online ? '在线' : '离线',
                      tone: _options[index].online
                          ? AppChipTone.good
                          : AppChipTone.bad,
                    ),
                    isLast: index == _options.length - 1,
                    onTap: connecting ? null : () => _bindOption(_options[index]),
                    showChevron: true,
                  ),
              ],
            ),
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('手动输入设备 ID', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 10),
                TextField(
                  controller: _deviceIdController,
                  style: TextStyle(fontSize: 14, color: tokens.fg),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _bindManual(),
                  decoration: _decoration(context, '例如 sim-dock-01'),
                ),
                const SizedBox(height: 10),
                AppButton(
                  label: connecting ? '正在绑定…' : '绑定这个 ID',
                  loading: connecting,
                  variant: AppButtonVariant.ghost,
                  onPressed: connecting ? null : _bindManual,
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

  Future<void> _bindOption(DeviceOption option) async {
    final device = Device.demo.copyWith(
      id: option.id,
      name: option.name.isEmpty ? option.id : option.name,
      online: option.online,
      ssid: '',
      paired: false,
    );
    await ref.read(pairingProvider.notifier).bindExisting(device);
  }

  Future<void> _bindManual() async {
    FocusScope.of(context).unfocus();
    final id = _deviceIdController.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{2,63}$').hasMatch(id)) {
      showAppToast(context, '设备 ID 需为 3–64 位小写字母、数字、下划线或中划线');
      return;
    }
    final device = Device.demo.copyWith(
      id: id,
      name: id,
      online: false,
      ssid: '',
      paired: false,
    );
    await ref.read(pairingProvider.notifier).bindExisting(device);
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
