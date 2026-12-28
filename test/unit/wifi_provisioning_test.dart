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

    test('payload carries backend endpoints after PASS', () {
      expect(
        ProvisioningProtocol.buildPayload(
          ssid: 'Home',
          password: 'pass1234',
          apiBase: 'http://192.168.3.9:8080',
          mqttUri: 'ws://192.168.3.9:8082/mqtt',
        ),
        'SSID:Home\nPASS:pass1234\n'
        'API:http://192.168.3.9:8080\n'
        'MQTT:ws://192.168.3.9:8082/mqtt\n',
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

    test('info decoding trims the identity JSON payload', () {
      expect(
        ProvisioningProtocol.decodeInfo(
          utf8.encode(' {"device_id":"cup-01","state":"sta"}\r\n'),
        ),
        '{"device_id":"cup-01","state":"sta"}',
      );
    });
  });

  group('ProvisioningIdentity', () {
    test('parses device id, name, firmware and state', () {
      final identity = ProvisioningIdentity.fromInfoJson({
        'device_id': 'SB-S3-0001',
        'name': '厨房水杯',
        'fw_version': '1.0.9',
        'state': 'sta',
      });
      expect(identity.deviceId, 'sb-s3-0001');
      expect(identity.name, '厨房水杯');
      expect(identity.fwVersion, '1.0.9');
      expect(identity.state, 'sta');
      expect(identity.isOnline, isTrue);
      expect(
        ProvisioningIdentity.fromInfoJson({
          'device_id': 'cup-01',
          'state': 'ap',
        }).isOnline,
        isFalse,
      );
      expect(
        ProvisioningIdentity.fromInfoJson({
          'device_id': 'cup-01',
          'state': 'ble',
        }).isOnline,
        isFalse,
      );
    });

    test('missing or empty device_id throws an explicit error', () {
      final matcher = throwsA(
        isA<WifiProvisionException>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('设备没有上报设备 ID'),
            contains('后台设备接入'),
            contains('整片烧录'),
          ),
        ),
      );
      expect(
        () => ProvisioningIdentity.fromInfoJson({
          'name': '旧固件',
          'fw_version': '1.0.5',
          'state': 'ap',
        }),
        matcher,
      );
      expect(
        () => ProvisioningIdentity.fromInfoJson({'device_id': '  '}),
        matcher,
      );
    });

    test('invalid device_id format is rejected', () {
      expect(
        () => ProvisioningIdentity.fromInfoJson({'device_id': 'A'}),
        throwsA(
          isA<WifiProvisionException>().having(
            (error) => error.message,
            'message',
            allOf(contains('格式不正确'), contains('整片烧录')),
          ),
        ),
      );
      expect(
        () => ProvisioningIdentity.fromInfoJson({'device_id': 'bad id!'}),
        throwsA(isA<WifiProvisionException>()),
      );
    });

    test('fromInfoText parses BLE info JSON and rejects empty/corrupt data', () {
      final identity = ProvisioningIdentity.fromInfoText(
        ' {"device_id":"cup-01","fw_version":"2.0.1","state":"ble"} ',
      );
      expect(identity.deviceId, 'cup-01');
      expect(identity.fwVersion, '2.0.1');
      expect(identity.isOnline, isFalse);
      expect(
        () => ProvisioningIdentity.fromInfoText(''),
        throwsA(
          isA<WifiProvisionException>().having(
            (error) => error.message,
            'message',
            contains('整片烧录'),
          ),
        ),
      );
      expect(
        () => ProvisioningIdentity.fromInfoText('not-json'),
        throwsA(
          isA<WifiProvisionException>().having(
            (error) => error.message,
            'message',
            allOf(contains('无法解析'), contains('整片烧录')),
          ),
        ),
      );
    });
  });

  group('BLE 配网目标筛选', () {
    test('accepts SB-CAM camera boards with the provisioning UUID', () {
      const uuids = [ProvisioningProtocol.serviceUuid];
      expect(
        isProvisioningAdvertisement(
          name: 'SB-CAM-0001',
          serviceUuids: uuids,
        ),
        isTrue,
      );
      expect(
        isProvisioningAdvertisement(
          name: 'sb-cam-0002',
          serviceUuids: uuids,
        ),
        isTrue,
      );
      expect(isProvisioningCameraName('SB-CAM-0001'), isTrue);
      expect(isProvisioningCameraName('SB-S3-0001'), isFalse);
    });

    test('accepts water cups by service UUID or legacy SB-S3 name', () {
      expect(
        isProvisioningAdvertisement(
          name: 'SB-S3-0001',
          serviceUuids: [ProvisioningProtocol.serviceUuid],
        ),
        isTrue,
      );
      expect(
        isProvisioningAdvertisement(
          name: 'XiaoBai',
          serviceUuids: [ProvisioningProtocol.serviceUuid.toUpperCase()],
        ),
        isTrue,
      );
      expect(
        isProvisioningAdvertisement(
          name: 'SB-S3-0002',
          serviceUuids: const [],
        ),
        isTrue,
      );
      expect(
        isProvisioningAdvertisement(
          name: 'Other',
          serviceUuids: const [],
        ),
        isFalse,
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

    test('scan preferId auto-selects the identified BLE device', () async {
      final notifier = WifiProvisioningNotifier(
        FakeWifiProvisioner(devices: const [_deviceA, _deviceB]),
      );
      addTearDown(notifier.dispose);

      // BLE remoteId 在 Android 上可能是大写 MAC，匹配不区分大小写。
      await notifier.scan(preferId: 'BB');

      expect(notifier.state.stage, WifiProvisionStage.ready);
      expect(notifier.state.selected?.id, 'bb');
    });

    test('scan preferId miss keeps the old first-device selection', () async {
      final notifier = WifiProvisioningNotifier(
        FakeWifiProvisioner(devices: const [_deviceA, _deviceB]),
      );
      addTearDown(notifier.dispose);

      await notifier.scan(preferId: 'not-found');

      expect(notifier.state.selected?.id, 'aa');
    });

    test('rescan without preferId keeps the current selection', () async {
      final notifier = WifiProvisioningNotifier(
        FakeWifiProvisioner(devices: const [_deviceA, _deviceB]),
      );
      addTearDown(notifier.dispose);

      await notifier.scan();
      notifier.select('bb');
      await notifier.scan();

      expect(notifier.state.selected?.id, 'bb');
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

    test('provision stores the WiFi in the account vault via callback', () async {
      final saved = <String>[];
      final notifier = WifiProvisioningNotifier(
        FakeWifiProvisioner(devices: const [_deviceA]),
        persistWifi: ({required String ssid, required String password}) async {
          saved.add('$ssid:$password');
        },
      );
      addTearDown(notifier.dispose);

      await notifier.scan();
      final ok = await notifier.provision(
        ssid: 'Home',
        password: 'pass1234',
        apiBase: 'http://192.168.3.9:8080',
        mqttUri: 'ws://192.168.3.9:8082/mqtt',
      );

      expect(ok, isTrue);
      expect(saved, ['Home:pass1234']);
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
