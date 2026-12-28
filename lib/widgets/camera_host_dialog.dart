import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/camera_provider.dart';
import '../providers/device_provider.dart';
import '../services/camera/lan_camera_client.dart';
import '../theme/app_tokens.dart';
import 'app_button.dart';
import 'app_dialog.dart';
import 'sketch/sketch_box.dart';

/// 配置设备局域网摄像头地址：支持手动填写 IP 或自动扫描当前 `/24` 局域网。
///
/// 返回保存后的地址（空串表示已清除），取消返回 null。
Future<String?> showCameraHostDialog(BuildContext context, WidgetRef ref) {
  final current = ref.read(cameraHostProvider) ?? '';
  return showCupertinoDialog<String>(
    context: context,
    builder: (dialogContext) => _CameraHostDialog(initialHost: current),
  );
}

class _CameraHostDialog extends ConsumerStatefulWidget {
  const _CameraHostDialog({required this.initialHost});

  final String initialHost;

  @override
  ConsumerState<_CameraHostDialog> createState() => _CameraHostDialogState();
}

class _CameraHostDialogState extends ConsumerState<_CameraHostDialog> {
  late final TextEditingController _controller;
  bool _scanning = false;
  String? _error;
  String? _status;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialHost);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _error = null;
      _status = '正在扫描当前 Wi-Fi 网段…';
    });
    final device = ref.read(deviceProvider);
    final match = await ref
        .read(lanCameraClientProvider)
        .discoverOnLan(
          expectedDeviceId: device.cameraMatchDeviceId,
          cameraOnly: device.hasSeparateCamera,
          currentHost: _controller.text.trim(),
        );
    if (!mounted) return;
    if (match != null) {
      _controller.text = match.host;
      setState(() {
        _scanning = false;
        _error = null;
        final idHint = match.deviceId.isNotEmpty ? '（${match.deviceId}）' : '';
        _status = '已找到摄像头 ${match.host}$idHint';
      });
    } else {
      setState(() {
        _scanning = false;
        _status = null;
        final target = device.hasSeparateCamera ? '摄像头' : '水杯';
        _error = '未扫描到设备，请确认手机与$target在同一 2.4G/局域网 Wi-Fi，或手动输入 IP';
      });
    }
  }

  Future<void> _save() async {
    final raw = _controller.text.trim();
    if (raw.isEmpty) {
      await ref.read(cameraHostProvider.notifier).clear();
      if (mounted) Navigator.of(context).pop('');
      return;
    }
    if (!LanCameraClient.isValidHost(raw)) {
      setState(() => _error = '请输入正确的局域网 IP，例如 192.168.3.183');
      return;
    }
    final normalized = LanCameraClient.normalizeHost(raw);
    await ref.read(cameraHostProvider.notifier).setHost(normalized);
    if (mounted) Navigator.of(context).pop(normalized);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final target = ref.watch(deviceProvider).hasSeparateCamera
        ? '独立摄像头'
        : '水杯';
    return AppDialog(
      title: '摄像头局域网地址',
      seed: 13,
      actions: [
        AppButton(
          label: '取消',
          variant: AppButtonVariant.ghost,
          height: 44,
          expand: true,
          onPressed: _scanning ? null : () => Navigator.of(context).pop(),
        ),
        AppButton(
          label: '保存',
          height: 44,
          expand: true,
          onPressed: _scanning ? null : _save,
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '手机与$target连在同一 Wi-Fi 时，App 可直连该地址查看实时画面（留空则清除）。',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
          SketchBox(
            fill: tokens.screenBg,
            stroke: tokens.line,
            strokeWidth: 1.2,
            radius: 10,
            seed: 5,
            shadow: false,
            doubleStroke: false,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: CupertinoTextField(
              controller: _controller,
              enabled: !_scanning,
              keyboardType: TextInputType.url,
              textAlign: TextAlign.center,
              placeholder: '例如 192.168.3.183',
              padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: const BoxDecoration(),
              style: TextStyle(fontSize: 16, color: tokens.fg),
              placeholderStyle: TextStyle(
                fontSize: 15,
                color: tokens.sub.withValues(alpha: 0.8),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
          ),
          const SizedBox(height: 10),
          AppButton(
            label: _scanning ? '正在扫描局域网…' : '自动扫描局域网',
            variant: AppButtonVariant.ghost,
            height: 40,
            expand: true,
            onPressed: _scanning ? null : _scan,
          ),
          if (_status != null) ...[
            const SizedBox(height: 8),
            Text(
              _status!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: tokens.good),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: tokens.bad),
            ),
          ],
        ],
      ),
    );
  }
}
