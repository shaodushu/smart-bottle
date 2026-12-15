import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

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

class WifiProvisionException implements Exception {
  const WifiProvisionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 把家庭 WiFi 凭据写入设备。抽成接口便于 widget 测试注入假实现。
abstract class WifiProvisioner {
  Future<List<ProvisioningDevice>> scan({
    Duration timeout = const Duration(seconds: 8),
  });

  Future<void> provision({
    required ProvisioningDevice device,
    required String ssid,
    required String password,
  });
}

class BleWifiProvisioner implements WifiProvisioner {
  static const Duration _connectTimeout = Duration(seconds: 15);
  static const Duration _statusTimeout = Duration(seconds: 12);


  static const MethodChannel _nativeChannel = MethodChannel('smart_bottle/wifi');

  /// Android 12+ 必须运行时授予「附近的设备/蓝牙」权限，否则 BLE 扫描结果为空。
  Future<void> _ensureAndroidBlePermission() async {
    if (!Platform.isAndroid) return;
    try {
      final result = await _nativeChannel.invokeMethod<String>(
        'requestBlePermissions',
      );
      if (result != 'granted') {
        throw const WifiProvisionException(
          '没有蓝牙权限，请在系统设置里允许本 App 使用蓝牙',
        );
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
    final targetService = ProvisioningProtocol.serviceUuid.toLowerCase();
    final results = FlutterBluePlus.onScanResults.listen((batch) {
      for (final result in batch) {
        final adv = result.advertisementData;
        final name = adv.advName.isNotEmpty
            ? adv.advName
            : result.device.platformName;
        final uuids = adv.serviceUuids
            .map((u) => u.toString().toLowerCase())
            .toList();
        final isBoard =
            uuids.any((u) => u.contains(targetService)) ||
            name.toUpperCase().startsWith('SB-S3');
        if (!isBoard) continue;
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
  Future<void> provision({
    required ProvisioningDevice device,
    required String ssid,
    required String password,
  }) async {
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
