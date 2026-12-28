import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import '../../services/camera/lan_camera_client.dart';
import '../../services/camera/live_frame_copy.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/posture.dart';
import '../../providers/camera_provider.dart';
import '../../providers/dependency_providers.dart';
import '../../providers/device_provider.dart';
import '../../providers/posture_provider.dart';
import '../../theme/app_tokens.dart';
import '../../utils/copywriting.dart';
import '../../utils/date_formats.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_chip.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/camera_host_dialog.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/mascot_view.dart';
import '../../widgets/sketch/blueprint.dart';
import '../../widgets/sketch/hand_number.dart';
import '../../widgets/status_banner.dart';

class PostureScreen extends ConsumerWidget {
  const PostureScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final state = ref.watch(postureProvider);
    final now = ref.watch(clockProvider).now();
    final day = state.day;
    final recent = day.recent(10);
    final empty = day.records.isEmpty;
    final checks = empty ? 0 : day.checks;
    final upright = empty ? 0 : day.uprightCount;
    final avg = empty ? 0 : day.avgScore;

    final offlineBanner =
        ref.watch(statusBannerVisibleProvider);
    return AppPageScaffold(
      wavyDivider: !offlineBanner,
      title: '坐姿记录',
      showBack: false,
      children: [
        Text(
          '${formatMonthDay(now)} · 只列有人在场的抽查',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        SizedBox(
          height: 44,
          child: Row(
            children: [
              GestureDetector(
                onTap: () => _openLiveView(context),
                behavior: HitTestBehavior.opaque,
                child: Semantics(
                  button: true,
                  label: '查看实时画面',
                  child: SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        AppIcon(
                          AppIcons.camera,
                          size: 16,
                          color: tokens.accent,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '查看实时画面',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: tokens.accentText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Spacer(),
              Text('随时可抽查', style: TextStyle(fontSize: 13, color: tokens.sub)),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: state.checking ? null : () => _checkNow(context, ref),
                behavior: HitTestBehavior.opaque,
                child: Semantics(
                  button: true,
                  enabled: !state.checking,
                  label: '现在抽查坐姿',
                  // 固定宽度：抽查中/空闲切换时按钮宽度不变，整行不会左右跳。
                  child: SizedBox(
                    height: 44,
                    width: 96,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (state.checking) ...[
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: tokens.accentText,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          state.checking ? '抽查中…' : '现在抽查',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: state.checking
                                ? tokens.sub
                                : tokens.accentText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 6),
          child: Text(
            state.lastCheckAt == null
                ? '抽查 = 当场抓拍一轮并判定（约 2 秒）；还没抽查过'
                : '上次抽查 ${_fmtTime(state.lastCheckAt!)} · ${state.lastCheckText ?? ''}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        const SizedBox(height: 4),
        TechHud(
          inset: 5,
          arm: 9,
          child: AppCard(
            child: Row(
              children: [
                Expanded(
                  child: _Stat(label: '今天抽查', value: '$checks', suffix: '次'),
                ),
                _Divider(tokens: tokens),
                Expanded(
                  child: _Stat(label: '坐姿良好', value: '$upright', suffix: '次'),
                ),
                _Divider(tokens: tokens),
                Expanded(
                  child: _Stat(label: '平均分', value: '$avg', suffix: '分'),
                ),
              ],
            ),
          ),
        ),
        const AppSectionLabel('最近 10 次有效抽查'),
        if (empty)
          const AppCard(
            child: EmptyState(
              title: '今天还没查过',
              body: '到点我自己看，你不用管。',
              hint: '无人轮次不会出现在这里。',
              illustration: 'assets/art/illustrations/hero_posture.png',
            ),
          )
        else
          AppList(
            children: [
              for (var i = 0; i < recent.length; i++)
                _RecordRow(record: recent[i], isLast: i == recent.length - 1),
            ],
          ),
        const SizedBox(height: 16),
        _Roast(text: Copywriting.postureRoast),
        const SizedBox(height: 14),
        Text(
          '规则：「现在抽查」= 当场抓拍一轮（约 2 秒）并判定，不设冷却、可随时点；有人才判定，没人显示「没检测到人」；平时每 15 秒自动识别一轮。80 分以下记为「不够直」；抽查到不够直会立刻播报坐姿提醒语音；点截图看大图。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Future<void> _checkNow(BuildContext context, WidgetRef ref) async {
    final message = await ref.read(postureProvider.notifier).checkNow();
    if (message != null && context.mounted) {
      showAppToast(context, message);
    }
  }

  Future<void> _openLiveView(BuildContext context) async {
    await showCupertinoDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const _LiveFrameDialog(),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.suffix});

  final String label;
  final String value;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            HandNumber(
              value,
              style: const TextStyle(fontSize: 22, height: 1.0),
              color: tokens.fg,
            ),
            const SizedBox(width: 3),
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(suffix, style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        ),
      ],
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider({required this.tokens});

  final AppTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 38, color: tokens.line);
  }
}

class _Roast extends StatelessWidget {
  const _Roast({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return AppCard(
      child: Row(
        children: [
          const MascotView(size: 26, mood: MascotMood.calm),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, height: 1.5, color: tokens.fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// 一条抽查记录（带截图的小缩略图）；点整行 → 大图；点大图关闭。
class _RecordRow extends ConsumerStatefulWidget {
  const _RecordRow({required this.record, required this.isLast});

  final PostureRecord record;
  final bool isLast;

  @override
  ConsumerState<_RecordRow> createState() => _RecordRowState();
}

class _RecordRowState extends ConsumerState<_RecordRow> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _RecordRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.record.frameId != widget.record.frameId && _bytes == null) {
      _load();
    }
  }

  Future<void> _load() async {
    final frameId = widget.record.frameId;
    if (frameId == null) return;
    try {
      final bytes = await ref
          .read(repositoryProvider)
          .postureFrameImage(frameId);
      if (mounted && bytes != null && bytes.isNotEmpty) {
        setState(() => _bytes = bytes);
      }
    } catch (_) {
      // 缩略图加载失败就先显示占位图标，不影响列表。
    }
  }

  void _openBig() {
    final bytes = _bytes;
    if (bytes == null) return;
    final record = widget.record;
    showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AppDialog(
          title:
              '${record.result.label} · ${record.score} 分 · ${record.timeLabel}',
          seed: 7,
          actions: [
            AppButton(
              label: '关闭',
              height: 44,
              expand: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
          ],
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(dialogContext).pop(),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final record = widget.record;
    final hasFrame = record.frameId != null;
    return AppListRow(
      title: record.result.label,
      subtitle: record.timeLabel,
      isLast: widget.isLast,
      onTap: hasFrame ? _openBig : null,
      leading: hasFrame
          ? ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 46,
                height: 46,
                child: _bytes != null
                    ? Image.memory(
                        _bytes!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      )
                    : Container(
                        color: tokens.card,
                        alignment: Alignment.center,
                        child: AppIcon(
                          AppIcons.photo,
                          size: 18,
                          color: tokens.sub,
                        ),
                      ),
              ),
            )
          : null,
      trailing: AppChip(
        label: '${record.score} 分',
        tone: record.result == PostureResult.upright
            ? AppChipTone.good
            : AppChipTone.bad,
      ),
    );
  }
}

/// 实时画面：优先局域网直连设备 /jpg（未配置时自动扫描），约 1 秒刷新一帧。
class _LiveFrameDialog extends ConsumerStatefulWidget {
  const _LiveFrameDialog();

  @override
  ConsumerState<_LiveFrameDialog> createState() => _LiveFrameDialogState();
}

class _LiveFrameDialogState extends ConsumerState<_LiveFrameDialog> {
  Uint8List? _bytes;
  String? _error;
  bool _loading = true;
  bool _scanning = false;
  bool _inFlight = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _initAndStart();
  }

  Future<void> _initAndStart() async {
    final host = await _validatedHost();
    if (!mounted) return;
    if (host == null || host.isEmpty) {
      await _autoScan();
    }
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _load());
  }

  /// 返回可用于局域网直连的地址。
  ///
  /// 主设备关联了独立摄像头时，即使地址是之前保存的也要按摄像头设备 ID 校验
  /// （回退只接受 camera-v1），避免把水杯主设备（旧一体板）误当独立摄像头；
  /// 校验不通过就清掉，让调用方重新扫描或回退后端。
  Future<String?> _validatedHost() async {
    final device = ref.read(deviceProvider);
    final host = ref.read(cameraHostProvider);
    if (!device.hasSeparateCamera || host == null || host.isEmpty) {
      return host;
    }
    final match = await ref
        .read(lanCameraClientProvider)
        .probeHost(
          host,
          expectedDeviceId: device.cameraMatchDeviceId,
          cameraOnly: true,
        );
    if (match != null) return host;
    await ref.read(cameraHostProvider.notifier).clear();
    return null;
  }

  Future<void> _autoScan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _loading = true;
      _error = null;
    });
    final device = ref.read(deviceProvider);
    await ref
        .read(cameraHostProvider.notifier)
        .autoDiscover(
          expectedDeviceId: device.cameraMatchDeviceId,
          cameraOnly: device.hasSeparateCamera,
        );
    if (!mounted) return;
    setState(() {
      _scanning = false;
    });
  }

  Future<void> _load() async {
    if (_scanning || _inFlight) return;
    _inFlight = true;
    try {
      final host = ref.read(cameraHostProvider);
      final device = ref.read(deviceProvider);
      final separate = device.hasSeparateCamera;
      Uint8List? bytes;
      var failure = '';
      var source = 'board';
      if (host != null && host.isNotEmpty) {
        try {
          bytes = await ref.read(lanCameraClientProvider).fetchJpeg(host);
        } on CameraInitFailed {
          failure = 'camera_unavailable';
        }
      }
      if (!mounted) return;
      // 局域网拿不到画面时回退后端：后端按关联摄像头 / 主设备 / 调试电脑相机
      // 取帧；调试电脑相机仍只在 debug 构建里附带 debug_camera=true。
      if (bytes == null) {
        final result = await ref.read(apiClientProvider).cameraFrame(device.id);
        bytes = result.bytes;
        source = result.source;
        final backendError = result.error;
        // 后端返回中文 detail（409 等）时优先展示；已知错误码沿用既有优先级
        // （局域网 camera_unavailable 比后端笼统错误更具体，computer_failed 除外）。
        if (backendError.isNotEmpty &&
            (failure.isEmpty ||
                backendError == 'computer_failed' ||
                !CameraLiveCopy.errorCodes.contains(backendError))) {
          failure = backendError;
        }
      }
      if (!mounted) return;
      if (bytes != null && bytes.isNotEmpty) {
        _showResult(bytes, source, '');
        return;
      }
      _showResult(
        null,
        '',
        CameraLiveCopy.errorMessage(error: failure, separateCamera: separate),
      );
    } catch (_) {
      if (mounted) _showResult(null, '', '实时画面连接失败，正在重试');
    } finally {
      _inFlight = false;
    }
  }

  String? _sourceHint;

  void _showResult(Uint8List? bytes, String source, String error) {
    final ok = bytes != null && bytes.isNotEmpty;
    final separate = ref.read(deviceProvider).hasSeparateCamera;
    final hint = ok
        ? CameraLiveCopy.successHint(
            source: source,
            separateCamera: separate,
          )
        : error;
    if (kDebugMode && hint != (_sourceHint ?? _error)) debugPrint('[camera] $hint');
    setState(() {
      // Never present a stale image as a live frame after a disconnect.
      _bytes = ok ? bytes : null;
      _error = ok ? null : error;
      _sourceHint = ok ? hint : null;
      _loading = false;
    });
  }

  Future<void> _configureHost() async {
    final result = await showCameraHostDialog(context, ref);
    if (result == null || !mounted) return;
    setState(() {
      _bytes = null;
      _error = null;
      _loading = true;
    });
    // 手动填写的地址也要按独立摄像头校验；被清除/不匹配时重新扫描，与打开时一致。
    final host = await _validatedHost();
    if (!mounted) return;
    if (host == null || host.isEmpty) {
      await _autoScan();
    }
    if (!mounted) return;
    await _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final host = ref.watch(cameraHostProvider);
    final statusHint = _scanning
        ? '正在扫描局域网内的摄像头…'
        : _error ?? _sourceHint ??
              (host != null && host.isNotEmpty
                  ? '局域网直连 $host · 约 1 秒刷新一次'
                  : '约 1 秒刷新一次');
    return AppDialog(
      title: '实时画面',
      seed: 11,
      actions: [
        AppButton(
          label: '地址',
          variant: AppButtonVariant.ghost,
          height: 44,
          expand: true,
          onPressed: _scanning ? null : _configureHost,
        ),
        AppButton(
          label: '关闭',
          height: 44,
          expand: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: _bytes != null
                  ? Image.memory(
                      _bytes!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    )
                  : Container(
                      color: tokens.card,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      child: (_loading || _scanning)
                          ? const CupertinoActivityIndicator()
                          : Text(
                              _error ?? '暂无画面',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: tokens.sub),
                            ),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            statusHint,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: tokens.sub),
          ),
        ],
      ),
    );
  }
}

String _fmtTime(DateTime time) {
  final h = time.hour.toString().padLeft(2, '0');
  final m = time.minute.toString().padLeft(2, '0');
  return '$h:$m';
}
