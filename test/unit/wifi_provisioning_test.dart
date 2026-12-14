import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bottle/providers/wifi_provisioning_provider.dart';
import 'package:smart_bottle/services/ble/provisioning_protocol.dart';
import 'package:smart_bottle/services/ble/wifi_provisioner.dart';

import '../helpers/fake_wifi_provisioner.dart';

const _deviceA = ProvisioningDevice(id: 'aa', name: 'SB-S3-0001', rssi: -40);
const _deviceB = ProvisioningDevice(id: 'bb', name: 'SB-S3-0002', rssi: -70);

void main() {
  group('ProvisioningProtocol', () {
    test('payload uses the firmware line format', () {
      expect(
        ProvisioningProtocol.buildPayload(ssid: 'Home', password: 'pass1234'),
        'SSID:Home\nPASS:pass1234\n',
      );
    });

    test('chunks are bounded by MTU and reassemble byte-for-byte', () {
      const payload = 'SSID:一个很长的中文 WiFi 名称\nPASS:pass1234\n';
      final chunks = ProvisioningProtocol.chunkPayload(payload, mtu: 23);
      expect(chunks, isNotEmpty);
      expect(chunks.every((chunk) => chunk.length <= 20), isTrue);
      expect(utf8.decode(chunks.expand((chunk) => chunk).toList()), payload);
    });

    test('small MTU falls back to the 20-byte default', () {
      expect(ProvisioningProtocol.chunkSizeForMtu(0), 20);
      expect(ProvisioningProtocol.chunkSizeForMtu(23), 20);
      expect(ProvisioningProtocol.chunkSizeForMtu(512), 180);
    });

    test('status decoding trims device padding', () {
      expect(
        ProvisioningProtocol.decodeStatus(utf8.encode(' saved\r\n')),
        'saved',
      );
    });
  });

  group('WifiProvisioningNotifier', () {
    test(
      'scan auto-selects the first device (BLE scan is RSSI sorted)',
      () async {
        final notifier = WifiProvisioningNotifier(
          FakeWifiProvisioner(devices: const [_deviceA, _deviceB]),
        );
        addTearDown(notifier.dispose);

        await notifier.scan();

        expect(notifier.state.stage, WifiProvisionStage.ready);
        expect(notifier.state.selected?.id, 'aa');
      },
    );

    test('empty scan reports a retryable failure', () async {
      final notifier = WifiProvisioningNotifier(FakeWifiProvisioner());
      addTearDown(notifier.dispose);

      await notifier.scan();

      expect(notifier.state.stage, WifiProvisionStage.failure);
      expect(notifier.state.error, contains('没找到附近的设备'));
    });

    test('provision passes trimmed ssid and the chosen device', () async {
      final provisioner = FakeWifiProvisioner(devices: const [_deviceA]);
      final notifier = WifiProvisioningNotifier(provisioner);
      addTearDown(notifier.dispose);

      await notifier.scan();
      notifier.select('aa');
      final ok = await notifier.provision(ssid: ' Home ', password: 'pass1234');

      expect(ok, isTrue);
      expect(notifier.state.stage, WifiProvisionStage.success);
      expect(provisioner.calls.single.ssid, 'Home');
      expect(provisioner.calls.single.deviceId, 'aa');
    });

    test('provision failure keeps the selected device for retry', () async {
      final notifier = WifiProvisioningNotifier(
        FakeWifiProvisioner(
          devices: const [_deviceA],
          provisionFailure: '写入 WiFi 失败，请靠近设备后重试',
        ),
      );
      addTearDown(notifier.dispose);

      await notifier.scan();
      final ok = await notifier.provision(ssid: 'Home', password: 'pass');

      expect(ok, isFalse);
      expect(notifier.state.stage, WifiProvisionStage.failure);
      expect(notifier.state.selected?.id, 'aa');
    });

    test('provision without a device fails before touching BLE', () async {
      final provisioner = FakeWifiProvisioner();
      final notifier = WifiProvisioningNotifier(provisioner);
      addTearDown(notifier.dispose);

      final ok = await notifier.provision(ssid: 'Home', password: 'pass');

      expect(ok, isFalse);
      expect(notifier.state.error, '请先选择要配网的设备');
      expect(provisioner.calls, isEmpty);
    });
  });
}
