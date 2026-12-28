import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

  /// 探测单个主机是否为 smart-bottle-s3 设备（读取 `/status`）。
  Future<LanCameraMatch?> probeHost(
    String host, {
    String? expectedDeviceId,
    Duration connectTimeout = const Duration(milliseconds: 300),
    Duration readTimeout = const Duration(milliseconds: 800),
  }) async {
    final normalized = normalizeHost(host);
    if (normalized.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final request = await client
          .getUrl(Uri.parse('http://$normalized/status'))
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

      final model = (decoded['model'] ?? '').toString();
      final deviceId = (decoded['device_id'] ?? '').toString();
      final fwVersion = (decoded['fw_version'] ?? '').toString();

      // 新固件带 model=smart-bottle-s3；兼容旧固件 1.0.5（wifi/psram/frames/fps 四字段）。
      final isSmartBottle =
          model == 'smart-bottle-s3' ||
          (decoded['wifi'] is String &&
              decoded['psram'] is num &&
              decoded['frames'] is num &&
              decoded['fps'] is num);
      if (!isSmartBottle) return null;

      final expected = expectedDeviceId?.trim().toLowerCase() ?? '';
      final exact =
          expected.isNotEmpty && deviceId.trim().toLowerCase() == expected;
      return LanCameraMatch(
        host: normalized,
        deviceId: deviceId,
        model: model.isEmpty ? 'smart-bottle-s3' : model,
        fwVersion: fwVersion,
        exactDeviceMatch: exact,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 扫描手机当前所在的 `/24` 局域网，寻找智能水杯摄像头。
  ///
  /// 优先匹配 [expectedDeviceId]；若 [currentHost] 可达直接返回。
  Future<LanCameraMatch?> discoverOnLan({
    String? expectedDeviceId,
    String? currentHost,
  }) async {
    if (currentHost != null && currentHost.trim().isNotEmpty) {
      final direct = await probeHost(
        currentHost,
        expectedDeviceId: expectedDeviceId,
        connectTimeout: const Duration(milliseconds: 700),
        readTimeout: const Duration(milliseconds: 1200),
      );
      if (direct != null) return direct;
    }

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
      return null;
    }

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
}
