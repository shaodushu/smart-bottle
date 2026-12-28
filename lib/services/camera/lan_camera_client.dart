import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../utils/validators.dart';

class CameraInitFailed implements Exception {
  const CameraInitFailed();
}

/// 局域网扫描命中结果。
class LanCameraMatch {
  const LanCameraMatch({
    required this.host,
    this.deviceId = '',
    this.model = '',
    this.fwVersion = '',
    this.exactDeviceMatch = false,
  });

  final String host;
  final String deviceId;
  final String model;
  final String fwVersion;
  final bool exactDeviceMatch;
}

/// 局域网 `/status` 识别出的水杯主设备（已联网设备免 BLE 添加）。
class LanBottleMatch {
  const LanBottleMatch({
    required this.host,
    required this.deviceId,
    required this.model,
    this.fwVersion = '',
  });

  final String host;
  final String deviceId;
  final String model;
  final String fwVersion;
}

/// 局域网直连 ESP32-S3 摄像头：支持拉取 `/jpg` 单帧和 `/24` 网段自动发现。
class LanCameraClient {
  const LanCameraClient();

  /// 规范化用户输入，提取 `host` 或 `host:port`（去掉协议与路径）。
  static String normalizeHost(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return '';
    if (!text.contains('://')) {
      text = 'http://$text';
    }
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) return '';
    if (uri.hasPort && uri.port != 80) {
      return '${uri.host}:${uri.port}';
    }
    return uri.host;
  }

  static final RegExp _ipv4Re = RegExp(
    r'^((25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(25[0-5]|2[0-4]\d|[01]?\d\d?)$',
  );
  static final RegExp _hostRe = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9.-]{0,62}$');

  static bool isValidHost(String raw) {
    final normalized = normalizeHost(raw);
    if (normalized.isEmpty) return false;
    final parts = normalized.split(':');
    if (parts.length > 2) return false;
    final host = parts[0];
    if (parts.length == 2) {
      final port = int.tryParse(parts[1]);
      if (port == null || port < 1 || port > 65535) return false;
    }
    return _ipv4Re.hasMatch(host) || _hostRe.hasMatch(host);
  }

  /// 直接从 `http://<host>/jpg` 拉取一帧 JPEG。
  Future<Uint8List?> fetchJpeg(
    String host, {
    Duration connectTimeout = const Duration(milliseconds: 1500),
    Duration readTimeout = const Duration(seconds: 3),
  }) async {
    final normalized = normalizeHost(host);
    if (normalized.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final request = await client
          .getUrl(Uri.parse('http://$normalized/jpg'))
          .timeout(connectTimeout);
      final response = await request.close().timeout(readTimeout);
      if (response.statusCode == 503) {
        final body = await utf8.decoder.bind(response).join().timeout(readTimeout);
        if (jsonDecode(body)['error'] == 'camera_unavailable') {
          throw const CameraInitFailed();
        }
        return null;
      }
      if (response.statusCode != 200) {
        await response.drain<void>();
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(readTimeout)) {
        builder.add(chunk);
        if (builder.length > 2 * 1024 * 1024) return null;
      }
      final bytes = builder.takeBytes();
      if (bytes.length < 4) return null;
      // JPEG SOI: 0xFF 0xD8
      if (bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
      return bytes;
    } on CameraInitFailed {
      rethrow;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 探测单个主机是否为摄像头设备（读取 `/status`）。
  ///
  /// 识别型号：
  /// - `camera-v1`：独立摄像头板；
  /// - `smart-bottle-s3`：旧款带摄像头一体板（含 1.0.5 无 model 的四字段旧固件）。
  ///
  /// [expectedDeviceId] 命中（不区分大小写）时 `exactDeviceMatch = true`。
  ///
  /// [cameraOnly] 用于主设备关联了独立摄像头的场景：只有精确命中摄像头设备 ID
  /// 才接受一体板；非精确的回退匹配只接受 `camera-v1`。这样扫描时不会把
  /// 智能水杯主设备（旧一体板）误当独立摄像头。默认 false = 旧一体板逻辑。
  Future<LanCameraMatch?> probeHost(
    String host, {
    String? expectedDeviceId,
    bool cameraOnly = false,
    Duration connectTimeout = const Duration(milliseconds: 300),
    Duration readTimeout = const Duration(milliseconds: 800),
  }) async {
    final normalized = normalizeHost(host);
    if (normalized.isEmpty) return null;
    final decoded = await _readStatus(
      normalized,
      connectTimeout: connectTimeout,
      readTimeout: readTimeout,
    );
    if (decoded == null) return null;

    final model = (decoded['model'] ?? '').toString();
    final deviceId = (decoded['device_id'] ?? '').toString();
    final fwVersion = (decoded['fw_version'] ?? '').toString();

    // 独立摄像头板显式上报 camera-v1；旧一体板有两种形态：
    // 新固件带 model=smart-bottle-s3，旧固件 1.0.5 只有 wifi/psram/frames/fps。
    // 其它型号（例如无摄像头主控 bottle-v2）即使带旧四字段也不当作摄像头。
    final isCameraV1 = model == 'camera-v1';
    final isAllInOne =
        model == 'smart-bottle-s3' ||
        (model.isEmpty &&
            decoded['wifi'] is String &&
            decoded['psram'] is num &&
            decoded['frames'] is num &&
            decoded['fps'] is num);
    if (!isCameraV1 && !isAllInOne) return null;

    final expected = expectedDeviceId?.trim().toLowerCase() ?? '';
    final exact =
        expected.isNotEmpty && deviceId.trim().toLowerCase() == expected;
    // 关联了独立摄像头时：精确命中摄像头设备 ID 才接受一体板；
    // 回退匹配只接受 camera-v1（旧一体板仍走默认的旧逻辑）。
    if (cameraOnly && !exact && !isCameraV1) return null;
    return LanCameraMatch(
      host: normalized,
      deviceId: deviceId,
      model: model.isEmpty ? 'smart-bottle-s3' : model,
      fwVersion: fwVersion,
      exactDeviceMatch: exact,
    );
  }

  /// 读取 `http://<host>/status` 的 JSON；不可达/非 200/非 JSON 返回 null。
  Future<Map<String, dynamic>?> _readStatus(
    String normalizedHost, {
    required Duration connectTimeout,
    required Duration readTimeout,
  }) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final request = await client
          .getUrl(Uri.parse('http://$normalizedHost/status'))
          .timeout(connectTimeout);
      final response = await request.close().timeout(readTimeout);
      if (response.statusCode != 200) {
        await response.drain<void>();
        return null;
      }
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(readTimeout);
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      return decoded;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 扫描手机当前所在的 `/24` 局域网，寻找摄像头。
  ///
  /// 优先匹配 [expectedDeviceId]；若 [currentHost] 可达直接返回。
  /// [cameraOnly] 见 [probeHost]：直连与回退匹配都遵守同一规则。
  Future<LanCameraMatch?> discoverOnLan({
    String? expectedDeviceId,
    String? currentHost,
    bool cameraOnly = false,
  }) async {
    if (currentHost != null && currentHost.trim().isNotEmpty) {
      final direct = await probeHost(
        currentHost,
        expectedDeviceId: expectedDeviceId,
        cameraOnly: cameraOnly,
        connectTimeout: const Duration(milliseconds: 700),
        readTimeout: const Duration(milliseconds: 1200),
      );
      if (direct != null) return direct;
    }

    final targets = await _lanTargets();
    if (targets.isEmpty) return null;

    LanCameraMatch? fallback;
    for (var i = 0; i < targets.length; i += 48) {
      final end = i + 48 > targets.length ? targets.length : i + 48;
      final batch = targets.sublist(i, end);
      LanCameraMatch? exactInBatch;
      await Future.wait(
        batch.map((candidate) async {
          if (exactInBatch != null) return;
          final match = await probeHost(
            candidate,
            expectedDeviceId: expectedDeviceId,
            cameraOnly: cameraOnly,
          );
          if (match == null) return;
          if (match.exactDeviceMatch) {
            exactInBatch ??= match;
          } else {
            fallback ??= match;
          }
        }),
      );
      if (exactInBatch != null) return exactInBatch;
    }
    return fallback;
  }

  /// 探测单个主机是否为水杯主设备（读取 `/status`）。
  ///
  /// 接受 `smart-bottle-s3`、`bottle-v2`，以及带合法 `device_id` 的旧 1.0.5
  /// 四字段形态（`model` 为空 + wifi/psram/frames/fps）。独立摄像头
  /// `camera-v1` 与其它型号一律排除；读不到合法 `device_id` 时也返回 null
  /// （没有 ID 无法添加/认领）。
  Future<LanBottleMatch?> probeBottle(
    String host, {
    Duration connectTimeout = const Duration(milliseconds: 300),
    Duration readTimeout = const Duration(milliseconds: 800),
  }) async {
    final normalized = normalizeHost(host);
    if (normalized.isEmpty) return null;
    final decoded = await _readStatus(
      normalized,
      connectTimeout: connectTimeout,
      readTimeout: readTimeout,
    );
    if (decoded == null) return null;

    final model = (decoded['model'] ?? '').toString().trim();
    final deviceId = normalizeDeviceId(
      (decoded['device_id'] ?? '').toString(),
    );
    if (deviceId == null) return null;
    final fwVersion = (decoded['fw_version'] ?? '').toString().trim();
    final isLegacy =
        model.isEmpty &&
        decoded['wifi'] is String &&
        decoded['psram'] is num &&
        decoded['frames'] is num &&
        decoded['fps'] is num;
    final isBottle =
        model == 'smart-bottle-s3' || model == 'bottle-v2' || isLegacy;
    if (!isBottle) return null;
    return LanBottleMatch(
      host: normalized,
      deviceId: deviceId,
      model: model.isEmpty ? 'smart-bottle-s3' : model,
      fwVersion: fwVersion,
    );
  }

  /// 在给定主机列表中探测水杯，按 IP 排序返回；批量并发避免 254 个串行超时。
  Future<List<LanBottleMatch>> probeBottles(Iterable<String> hosts) async {
    final targets = hosts.toList();
    final found = <LanBottleMatch>[];
    for (var i = 0; i < targets.length; i += 48) {
      final end = i + 48 > targets.length ? targets.length : i + 48;
      final batch = targets.sublist(i, end);
      await Future.wait(
        batch.map((host) async {
          final match = await probeBottle(host);
          if (match != null) found.add(match);
        }),
      );
    }
    found.sort(_compareBottleHost);
    return found;
  }

  /// 扫描手机当前所在的 `/24` 局域网，列出在线水杯（排除 camera-v1）。
  ///
  /// 已联网的 smart-bottle-s3 / bottle-v2 固件可能关闭 BLE 广播，此时用这里
  /// 通过 `/status` 拿到 device_id 直接认领；不依赖 BLE 权限。
  Future<List<LanBottleMatch>> discoverBottlesOnLan() async {
    final targets = await _lanTargets();
    if (targets.isEmpty) return const [];
    return probeBottles(targets);
  }

  Future<List<String>> _lanTargets() async {
    final targets = <String>[];
    final selfIps = <String>{};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final ni in interfaces) {
        for (final addr in ni.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
          selfIps.add(ip);
          final parts = ip.split('.');
          if (parts.length != 4) continue;
          final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
          for (var i = 1; i <= 254; i++) {
            final candidate = '$prefix.$i';
            if (!selfIps.contains(candidate) && !targets.contains(candidate)) {
              targets.add(candidate);
            }
          }
        }
      }
    } catch (_) {
      return const [];
    }
    return targets;
  }

  static int _compareBottleHost(LanBottleMatch a, LanBottleMatch b) {
    final pa = a.host.split(':').first.split('.');
    final pb = b.host.split(':').first.split('.');
    if (pa.length == 4 && pb.length == 4) {
      for (var i = 0; i < 4; i++) {
        final diff = (int.tryParse(pa[i]) ?? 0).compareTo(
          int.tryParse(pb[i]) ?? 0,
        );
        if (diff != 0) return diff;
      }
    }
    return a.host.compareTo(b.host);
  }
}
