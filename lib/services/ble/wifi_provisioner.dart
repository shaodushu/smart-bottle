import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../utils/validators.dart';
import 'provisioning_protocol.dart';

/// 扫描到的、支持配网服务的 BLE 设备。
class ProvisioningDevice {
  const ProvisioningDevice({
    required this.id,
    required this.name,
    required this.rssi,
  });

  final String id;
  final String name;
  final int rssi;
}

/// 摄像头板（camera-v1）广播名以 `SB-CAM` 开头；水杯添加流程必须跳过它。
bool isProvisioningCameraName(String name) =>
    name.trim().toUpperCase().startsWith('SB-CAM');

/// 判断一条 BLE 广播是否属于水杯配网目标。
///
/// - 摄像头板 `SB-CAM-*` 即使广播同一个配网服务 UUID 也跳过；
/// - 水杯接受带配网服务 UUID 的设备（旧固件无 `model` 也能识别），
///   以及只有 `SB-S3` 广播名前缀的旧设备。
bool isBottleProvisioningAdvertisement({
  required String name,
  required Iterable<String> serviceUuids,
}) {
  final upperName = name.trim().toUpperCase();
  if (upperName.startsWith('SB-CAM')) return false;
  final target = ProvisioningProtocol.serviceUuid.toLowerCase();
  final hasService = serviceUuids.any(
    (uuid) => uuid.trim().toLowerCase().contains(target),
  );
  return hasService || upperName.startsWith('SB-S3');
}

class WifiProvisionException implements Exception {
  const WifiProvisionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 从设备 BLE info 特征读到的身份信息。
///
/// 固件 info 特征（[ProvisioningProtocol.infoUuid]，READ）返回 JSON：
/// `{"device_id": "...", "name": "...", "fw_version": "...", "state": "sta"}`。
/// `state == "sta"` 表示设备已经连上 WiFi（此时固件通常会关闭 BLE 广播）。
class ProvisioningIdentity {
  const ProvisioningIdentity({
    required this.deviceId,
    this.name = '',
    this.model = '',
    this.fwVersion = '',
    this.state = '',
  });

  final String deviceId;
  final String name;
  /// 固件 info 中的硬件型号；旧 `smart-bottle-s3` 固件没有该字段时为空。
  final String model;
  final String fwVersion;
  final String state;

  /// 设备是否已连上 WiFi（`state == "sta"`）。
  bool get isOnline => state.trim().toLowerCase() == 'sta';

  /// 空 `device_id` 的统一错误：读不到就明确提示整片烧录，不静默。
  static const String missingDeviceIdMessage =
      '设备没有上报设备 ID，无法识别。请确认设备按「后台设备接入 / 整片烧录」流程烧录；仍不行请重新整片烧录后再试';

  /// 解析 info JSON；`device_id` 为空/非法时抛 [WifiProvisionException]。
  factory ProvisioningIdentity.fromInfoJson(Map<String, dynamic> json) {
    final rawId = (json['device_id'] ?? '').toString().trim();
    if (rawId.isEmpty) {
      throw const WifiProvisionException(missingDeviceIdMessage);
    }
    final deviceId = normalizeDeviceId(rawId);
    if (deviceId == null) {
      throw const WifiProvisionException(
        '设备上报的设备 ID 格式不正确，无法识别。请重新整片烧录固件（后台设备接入）后再试',
      );
    }
    return ProvisioningIdentity(
      deviceId: deviceId,
      name: (json['name'] ?? '').toString().trim(),
      model: (json['model'] ?? '').toString().trim().toLowerCase(),
      fwVersion: (json['fw_version'] ?? '').toString().trim(),
      state: (json['state'] ?? '').toString().trim(),
    );
  }

  /// 解析 info 特征返回的 UTF-8 JSON 文本；空/损坏时同样给出明确错误。
  factory ProvisioningIdentity.fromInfoText(String raw) {
    final text = raw.trim();
    if (text.isEmpty) {
      throw const WifiProvisionException(missingDeviceIdMessage);
    }
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      throw const WifiProvisionException(
        '设备身份信息无法解析，请确认已按「后台设备接入 / 整片烧录」烧录整片固件后再试',
      );
    }
    if (decoded is! Map) {
      throw const WifiProvisionException(
        '设备身份信息格式不正确，请确认已按「后台设备接入 / 整片烧录」烧录整片固件后再试',
      );
    }
    return ProvisioningIdentity.fromInfoJson({
      for (final entry in decoded.entries) entry.key.toString(): entry.value,
    });
  }
}

/// 把家庭 WiFi 凭据写入设备。抽成接口便于 widget 测试注入假实现。
abstract class WifiProvisioner {
  Future<List<ProvisioningDevice>> scan({
    Duration timeout = const Duration(seconds: 8),
  });

  /// 连接设备并读取 BLE info 特征，拿到设备 ID / 名称 / 固件 / 联网状态。
  Future<ProvisioningIdentity> identify(ProvisioningDevice device);

  Future<void> provision({
    required ProvisioningDevice device,
    required String ssid,
    required String password,
  });
}

class BleWifiProvisioner implements WifiProvisioner {
  static const Duration _connectTimeout = Duration(seconds: 15);
  static const Duration _statusTimeout = Duration(seconds: 12);

  static const MethodChannel _nativeChannel = MethodChannel(
    'smart_bottle/wifi',
  );

  /// Android 12+ 必须运行时授予「附近的设备/蓝牙」权限，否则 BLE 扫描结果为空。
  Future<void> _ensureAndroidBlePermission() async {
    if (!Platform.isAndroid) return;
    try {
      final result = await _nativeChannel.invokeMethod<String>(
        'requestBlePermissions',
      );
      if (result != 'granted') {
        throw const WifiProvisionException('没有蓝牙权限，请在系统设置里允许本 App 使用蓝牙');
      }
    } on PlatformException catch (error) {
      throw WifiProvisionException(
        error.message ?? '没有蓝牙权限，请在系统设置里允许本 App 使用蓝牙',
      );
    } on MissingPluginException {
      // 测试环境/非 Android 没有该通道，交给 flutter_blue_plus 自行处理。
    }
  }

  @override
  Future<List<ProvisioningDevice>> scan({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    await _ensureAndroidBlePermission();
    if (!await FlutterBluePlus.isSupported) {
      throw const WifiProvisionException('当前设备不支持蓝牙');
    }
    final adapter = await FlutterBluePlus.adapterState
        .where((state) => state != BluetoothAdapterState.unknown)
        .first
        .timeout(
          const Duration(seconds: 4),
          onTimeout: () {
            throw const WifiProvisionException('蓝牙状态未知，请检查系统权限');
          },
        );
    _ensureAdapterOn(adapter);

    final found = <String, ProvisioningDevice>{};
    final results = FlutterBluePlus.onScanResults.listen((batch) {
      for (final result in batch) {
        final adv = result.advertisementData;
        final name = adv.advName.isNotEmpty
            ? adv.advName
            : result.device.platformName;
        final uuids = adv.serviceUuids
            .map((u) => u.toString().toLowerCase())
            .toList();
        // 摄像头板 SB-CAM 也广播同一个配网服务 UUID，必须先排除。
        if (!isBottleProvisioningAdvertisement(
          name: name,
          serviceUuids: uuids,
        )) {
          continue;
        }
        found[result.device.remoteId.str] = ProvisioningDevice(
          id: result.device.remoteId.str,
          name: name.isEmpty ? 'SB-S3 设备' : name,
          rssi: result.rssi,
        );
      }
    });

    try {
      // 不依赖 withServices：Windows(WinRT) 后端在名字位于 scan response
      // 时过滤不稳定，导致「找不到设备」。改为全量扫描 + 本地按服务 UUID /
      // SB-S3 前缀筛选。
      await FlutterBluePlus.startScan(timeout: timeout);
      await FlutterBluePlus.isScanning
          .where((scanning) => !scanning)
          .first
          .timeout(timeout + const Duration(seconds: 4));
    } on WifiProvisionException {
      rethrow;
    } on FlutterBluePlusException catch (error) {
      throw WifiProvisionException(_mapError(error, '搜索设备失败'));
    } on TimeoutException {
      throw const WifiProvisionException('搜索设备超时，请靠近设备后重试');
    } finally {
      await results.cancel();
      if (FlutterBluePlus.isScanningNow) {
        await FlutterBluePlus.stopScan();
      }
    }

    final devices = found.values.toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    return devices;
  }

  @override
  Future<ProvisioningIdentity> identify(ProvisioningDevice device) async {
    if (isProvisioningCameraName(device.name)) {
      throw const WifiProvisionException('这是独立摄像头，不是智能水杯；摄像头请在管理后台关联到水杯主机');
    }
    await _ensureAndroidBlePermission();
    final target = BluetoothDevice.fromId(device.id);
    try {
      await FlutterBluePlus.stopScan();
      await target.connect(
        license: License.nonprofit,
        timeout: _connectTimeout,
      );
      final services = await target.discoverServices();
      final service = _firstWhereOrNull(
        services,
        (item) => item.uuid == Guid(ProvisioningProtocol.serviceUuid),
      );
      if (service == null) {
        throw const WifiProvisionException(
          '设备未提供配网服务，请确认是智能水杯并已按「后台设备接入 / 整片烧录」烧录固件',
        );
      }
      final info = _firstWhereOrNull(
        service.characteristics,
        (item) => item.uuid == Guid(ProvisioningProtocol.infoUuid),
      );
      if (info == null) {
        throw const WifiProvisionException(
          '设备缺少身份信息，读不到设备 ID。请按「后台设备接入 / 整片烧录」重新烧录整片固件后再试',
        );
      }
      final value = await info.read().timeout(_statusTimeout);
      final identity = ProvisioningIdentity.fromInfoText(
        ProvisioningProtocol.decodeInfo(value),
      );
      // 广播名可能为空或只有服务 UUID；最终再按 info 的 model/name 拒绝摄像头板。
      if (identity.model == 'camera-v1' || isProvisioningCameraName(identity.name)) {
        throw const WifiProvisionException(
          '这是独立摄像头，不是智能水杯；摄像头请在管理后台关联到水杯主机',
        );
      }
      return identity;
    } on WifiProvisionException {
      rethrow;
    } on FlutterBluePlusException catch (error) {
      throw WifiProvisionException(
        _mapError(
          error,
          '读取设备身份失败，请确认已按「后台设备接入 / 整片烧录」烧录整片固件并靠近设备后重试',
        ),
      );
    } on TimeoutException {
      throw const WifiProvisionException('读取设备身份超时，请靠近设备后重试');
    } finally {
      try {
        await target.disconnect();
      } catch (_) {
        // 识别结束主动断开；设备已断开时忽略。
      }
    }
  }

  @override
  Future<void> provision({
    required ProvisioningDevice device,
    required String ssid,
    required String password,
  }) async {
    if (isProvisioningCameraName(device.name)) {
      throw const WifiProvisionException('这是独立摄像头，不是智能水杯；摄像头请在管理后台关联到水杯主机');
    }
    await _ensureAndroidBlePermission();
    final target = BluetoothDevice.fromId(device.id);
    StreamSubscription<List<int>>? statusSub;
    try {
      await FlutterBluePlus.stopScan();
      await target.connect(
        license: License.nonprofit,
        timeout: _connectTimeout,
      );
      final services = await target.discoverServices();
      final service = _firstWhereOrNull(
        services,
        (item) => item.uuid == Guid(ProvisioningProtocol.serviceUuid),
      );
      if (service == null) {
        throw const WifiProvisionException('设备未提供配网服务，请确认固件已更新');
      }
      final data = _firstWhereOrNull(
        service.characteristics,
        (item) => item.uuid == Guid(ProvisioningProtocol.dataUuid),
      );
      final status = _firstWhereOrNull(
        service.characteristics,
        (item) => item.uuid == Guid(ProvisioningProtocol.statusUuid),
      );
      if (data == null || status == null) {
        throw const WifiProvisionException('配网特征值缺失，请确认固件已更新');
      }

      final saved = Completer<void>();
      statusSub = status.onValueReceived.listen((value) {
        if (saved.isCompleted) return;
        final text = ProvisioningProtocol.decodeStatus(value);
        if (text == ProvisioningProtocol.statusSaved) {
          saved.complete();
        } else if (text.startsWith(ProvisioningProtocol.statusErrorPrefix)) {
          saved.completeError(WifiProvisionException(_statusMessage(text)));
        }
      });
      await status.setNotifyValue(true);

      final payload = ProvisioningProtocol.buildPayload(
        ssid: ssid,
        password: password,
      );
      for (final chunk in ProvisioningProtocol.chunkPayload(
        payload,
        mtu: target.mtuNow,
      )) {
        await data.write(chunk);
      }

      await saved.future.timeout(
        _statusTimeout,
        onTimeout: () =>
            throw const WifiProvisionException('设备没有确认保存，请靠近设备后重试'),
      );
    } on WifiProvisionException {
      rethrow;
    } on FlutterBluePlusException catch (error) {
      throw WifiProvisionException(_mapError(error, '写入 WiFi 失败'));
    } on TimeoutException {
      throw const WifiProvisionException('连接设备超时，请靠近设备后重试');
    } finally {
      await statusSub?.cancel();
      try {
        await target.disconnect();
      } catch (_) {
        // 设备保存后会自动重启，断开失败不影响配网结果。
      }
    }
  }

  void _ensureAdapterOn(BluetoothAdapterState state) {
    switch (state) {
      case BluetoothAdapterState.unauthorized:
        throw const WifiProvisionException('没有蓝牙权限，请在系统设置里允许本 App 使用蓝牙');
      case BluetoothAdapterState.off:
      case BluetoothAdapterState.turningOff:
        throw const WifiProvisionException('蓝牙未开启，请打开蓝牙后重试');
      case BluetoothAdapterState.unavailable:
        throw const WifiProvisionException('当前设备不支持蓝牙');
      case BluetoothAdapterState.unknown:
      case BluetoothAdapterState.turningOn:
      case BluetoothAdapterState.on:
        return;
    }
  }

  String _statusMessage(String status) {
    if (status == 'error:ssid empty') return 'WiFi 名称不能为空';
    if (status == 'error:ssid too long') return 'WiFi 名称过长';
    if (status == 'error:pass too long') return 'WiFi 密码过长';
    if (status == 'error:unknown command') return '设备不支持这条配网指令';
    return '设备拒绝了 WiFi 信息（$status）';
  }

  T? _firstWhereOrNull<T>(Iterable<T> items, bool Function(T item) test) {
    for (final item in items) {
      if (test(item)) return item;
    }
    return null;
  }

  String _mapError(FlutterBluePlusException error, String fallback) {
    final text = '${error.description ?? ''} ${error.code ?? ''}'.toLowerCase();
    if (text.contains('unauthorized') || text.contains('permission')) {
      return '没有蓝牙权限，请在系统设置里允许本 App 使用蓝牙';
    }
    if (text.contains('turned off') || text.contains('bluetooth off')) {
      return '蓝牙未开启，请打开蓝牙后重试';
    }
    if (text.contains('timeout') || text.contains('timed out')) {
      return '蓝牙连接超时，请靠近设备后重试';
    }
    return fallback;
  }
}
