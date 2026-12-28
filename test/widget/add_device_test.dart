import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:smart_bottle/providers/camera_provider.dart';
import 'package:smart_bottle/providers/device_provider.dart';
import 'package:smart_bottle/screens/onboarding/add_device_screen.dart';
import 'package:smart_bottle/services/ble/wifi_provisioner.dart';
import 'package:smart_bottle/services/camera/lan_camera_client.dart';
import 'package:smart_bottle/theme/app_theme.dart';
import 'package:smart_bottle/widgets/app_button.dart';

import '../helpers/fake_wifi_provisioner.dart';
import '../helpers/test_harness.dart';

/// 测试用局域网发现：不扫描真实网段，直接返回给定水杯。
class _FakeLanClient extends LanCameraClient {
  _FakeLanClient({this.bottles = const []});

  final List<LanBottleMatch> bottles;
  int discoverCalls = 0;

  @override
  Future<List<LanBottleMatch>> discoverBottlesOnLan() async {
    discoverCalls += 1;
    return bottles;
  }
}

const _bleDevice = ProvisioningDevice(
  id: 'ble-aa',
  name: 'SB-S3-0001',
  rssi: -40,
);
const _cameraDevice = ProvisioningDevice(
  id: 'ble-cam',
  name: 'SB-CAM-0001',
  rssi: -30,
);
const _infoA = {
  'device_id': 'sb-s3-0001',
  'name': '厨房水杯',
  'fw_version': '1.0.9',
  'state': 'sta',
};

Future<TestHarness> _pumpAddDevice(
  WidgetTester tester, {
  required FakeWifiProvisioner provisioner,
  _FakeLanClient? lan,
}) async {
  final harness = await createHarness(
    wifiProvisioner: provisioner,
    extraOverrides: [
      if (lan != null) lanCameraClientProvider.overrideWithValue(lan),
    ],
  );
  addTearDown(harness.container.dispose);
  final router = GoRouter(
    initialLocation: '/add-device',
    routes: [
      GoRoute(
        path: '/add-device',
        builder: (context, state) => const AddDeviceScreen(),
      ),
      GoRoute(
        path: '/add-device/wifi',
        builder: (context, state) {
          final q = state.uri.queryParameters;
          return Text(
            'wifi:${q['device'] ?? ''}:${q['ble'] ?? ''}:${q['then'] ?? ''}',
          );
        },
      ),
      GoRoute(
        path: '/add-device/claim',
        builder: (context, state) =>
            Text('claim:${state.uri.queryParameters['device'] ?? ''}'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: MaterialApp.router(
        theme: AppTheme.journal(),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _bringIntoView(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      220,
      scrollable: find.byType(Scrollable).first,
    );
  } else {
    await tester.ensureVisible(finder);
  }
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final finder = find.text(text);
  await _bringIntoView(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

AppButton _button(WidgetTester tester, String label) =>
    tester.widget<AppButton>(find.widgetWithText(AppButton, label));

Future<void> _expectButtonEnabled(WidgetTester tester, String label) async {
  await _bringIntoView(tester, find.text(label));
  expect(_button(tester, label).onPressed, isNotNull, reason: '$label 应可用');
}

Future<void> _expectButtonDisabled(WidgetTester tester, String label) async {
  await _bringIntoView(tester, find.text(label));
  expect(_button(tester, label).onPressed, isNull, reason: '$label 应禁用');
}

void main() {
  testWidgets('main flow has no device ID input and does not auto-scan BLE', (
    tester,
  ) async {
    final provisioner = FakeWifiProvisioner(
      devices: const [_bleDevice],
      infoJson: const {'ble-aa': _infoA},
    );
    await _pumpAddDevice(tester, provisioner: provisioner);

    // 主流程不显示可编辑设备 ID 输入框；进页面不自动触发真实 BLE 扫描。
    expect(find.byType(CupertinoTextField), findsNothing);
    expect(provisioner.scanCalls, 0);
    expect(provisioner.identifyCalls, isEmpty);

    await _bringIntoView(tester, find.text('扫描附近设备'));
    expect(find.text('扫描附近设备'), findsOneWidget);
    await _bringIntoView(tester, find.text('设备已联网？在局域网查找'));
    expect(find.text('设备已联网？在局域网查找'), findsOneWidget);

    // 识别成功前两个主按钮都是禁用的。
    await _expectButtonDisabled(tester, '下一步：连接设备 WiFi');
    await _expectButtonDisabled(tester, '设备已联网，直接认领');
  });

  testWidgets('scan + tap identifies the device and jumps to WiFi with ble', (
    tester,
  ) async {
    final provisioner = FakeWifiProvisioner(
      devices: const [_bleDevice, _cameraDevice],
      infoJson: const {
        'ble-aa': _infoA,
        'ble-cam': {'device_id': 'cam-0001', 'name': 'SB-CAM-0001'},
      },
    );
    await _pumpAddDevice(tester, provisioner: provisioner);

    await _tapText(tester, '扫描附近设备');
    expect(provisioner.scanCalls, 1);
    // 摄像头板也支持通过 BLE 修改 WiFi，因此会出现在附近设备列表。
    expect(find.text('SB-CAM-0001'), findsOneWidget);
    expect(find.text('SB-S3-0001'), findsOneWidget);

    await _tapText(tester, 'SB-S3-0001');
    expect(provisioner.identifyCalls, ['ble-aa']);
    expect(find.text('已识别设备'), findsOneWidget);
    expect(find.text('sb-s3-0001'), findsOneWidget);
    expect(find.textContaining('厨房水杯'), findsOneWidget);
    expect(find.textContaining('固件 v1.0.9'), findsOneWidget);
    expect(find.text('已联网'), findsOneWidget);

    await _expectButtonEnabled(tester, '下一步：连接设备 WiFi');
    await _expectButtonEnabled(tester, '设备已联网，直接认领');

    await _tapText(tester, '下一步：连接设备 WiFi');
    // 带识别出的 device 与 BLE remoteId（ble），供 WiFi 配网页自动选中。
    expect(find.text('wifi:sb-s3-0001:ble-aa:claim'), findsOneWidget);
  });

  testWidgets('camera board can update WiFi without account claim', (
    tester,
  ) async {
    final provisioner = FakeWifiProvisioner(
      devices: const [_cameraDevice],
      infoJson: const {
        'ble-cam': {
          'device_id': 'cam-0001',
          'name': 'SB-CAM-0001',
          'model': 'camera-v1',
          'fw_version': '1.0.2',
          'state': 'sta',
        },
      },
    );
    await _pumpAddDevice(tester, provisioner: provisioner);

    await _tapText(tester, '扫描附近设备');
    await _tapText(tester, 'SB-CAM-0001');
    expect(find.text('已识别设备'), findsOneWidget);
    expect(find.text('下一步：修改摄像头 WiFi'), findsOneWidget);
    expect(find.text('设备已联网，直接认领'), findsNothing);

    await _tapText(tester, '下一步：修改摄像头 WiFi');
    expect(find.text('wifi:cam-0001:ble-cam:'), findsOneWidget);
  });

  testWidgets('identified device can be claimed directly with its device ID', (
    tester,
  ) async {
    final provisioner = FakeWifiProvisioner(
      devices: const [_bleDevice],
      infoJson: const {
        'ble-aa': {
          'device_id': 'cup-ble-01',
          'name': '书房水杯',
          'fw_version': '1.0.9',
          'state': 'sta',
        },
      },
    );
    await _pumpAddDevice(tester, provisioner: provisioner);

    await _tapText(tester, '扫描附近设备');
    await _tapText(tester, 'SB-S3-0001');
    expect(find.text('cup-ble-01'), findsOneWidget);

    await _tapText(tester, '设备已联网，直接认领');
    expect(find.text('claim:cup-ble-01'), findsOneWidget);
  });

  testWidgets('device without device_id shows an explicit flashing error', (
    tester,
  ) async {
    final provisioner = FakeWifiProvisioner(
      devices: const [
        ProvisioningDevice(id: 'ble-bb', name: 'SB-S3-0002', rssi: -50),
      ],
      infoJson: const {
        'ble-bb': {'name': '旧固件', 'fw_version': '1.0.5', 'state': 'ap'},
      },
    );
    await _pumpAddDevice(tester, provisioner: provisioner);

    await _tapText(tester, '扫描附近设备');
    await _tapText(tester, 'SB-S3-0002');

    // 读不到 device_id 不能静默：明确提示用后台设备接入/整片烧录。
    expect(find.textContaining('设备没有上报设备 ID'), findsOneWidget);
    expect(find.textContaining('整片烧录'), findsOneWidget);
    expect(find.text('已识别设备'), findsNothing);
    await _expectButtonDisabled(tester, '下一步：连接设备 WiFi');
    await _expectButtonDisabled(tester, '设备已联网，直接认领');
  });

  testWidgets('online LAN cups can be found and claimed without BLE', (
    tester,
  ) async {
    final provisioner = FakeWifiProvisioner();
    final lan = _FakeLanClient(
      bottles: const [
        LanBottleMatch(
          host: '192.168.3.50',
          deviceId: 'cup-lan-01',
          model: 'bottle-v2',
          fwVersion: '2.0.1',
        ),
        LanBottleMatch(
          host: '192.168.3.51',
          deviceId: 'sb-s3-0002',
          model: 'smart-bottle-s3',
          fwVersion: '1.0.9',
        ),
      ],
    );
    await _pumpAddDevice(tester, provisioner: provisioner, lan: lan);

    await _tapText(tester, '设备已联网？在局域网查找');
    expect(lan.discoverCalls, 1);
    // 局域网兜底完全不走 BLE 扫描/识别。
    expect(provisioner.scanCalls, 0);
    expect(provisioner.identifyCalls, isEmpty);

    expect(find.text('cup-lan-01'), findsOneWidget);
    expect(find.text('sb-s3-0002'), findsOneWidget);
    expect(find.textContaining('智能水杯 v2'), findsOneWidget);
    expect(find.textContaining('固件 v2.0.1'), findsOneWidget);
    expect(find.textContaining('IP 192.168.3.50'), findsOneWidget);

    await _tapText(tester, 'cup-lan-01');
    expect(find.text('已识别设备'), findsOneWidget);
    expect(find.text('已联网'), findsOneWidget);
    // 局域网发现说明设备已联网、BLE 已关闭：不再显示需要蓝牙的“连接设备 WiFi”。
    expect(find.text('下一步：连接设备 WiFi'), findsNothing);
    await _expectButtonEnabled(tester, '设备已联网，直接认领');

    await _tapText(tester, '设备已联网，直接认领');
    expect(find.text('claim:cup-lan-01'), findsOneWidget);
  });

  testWidgets('manual device ID fallback still opens WiFi setup', (
    tester,
  ) async {
    final provisioner = FakeWifiProvisioner();
    await _pumpAddDevice(tester, provisioner: provisioner);

    await _tapText(tester, '手动输入设备 ID / 旧设备绑定码');
    final fields = find.byType(CupertinoTextField);
    expect(fields, findsNWidgets(2));

    await _bringIntoView(tester, fields.at(0));
    await tester.enterText(fields.at(0), 'Old-Device-01');
    await tester.pumpAndSettle();
    await _expectButtonEnabled(tester, '下一步：连接设备 WiFi');

    await _tapText(tester, '下一步：连接设备 WiFi');
    // 手动兜底没有 BLE id，不传 ble。
    expect(find.text('wifi:old-device-01::claim'), findsOneWidget);
  });

  testWidgets('identified BLE device wins over a stale manual draft', (
    tester,
  ) async {
    final provisioner = FakeWifiProvisioner(
      devices: const [_bleDevice],
      infoJson: const {
        'ble-aa': {
          'device_id': 'sb-s3-0001',
          'name': '厨房水杯',
          'fw_version': '1.0.9',
          'state': 'ble',
        },
      },
    );
    await _pumpAddDevice(tester, provisioner: provisioner);

    await _tapText(tester, '手动输入设备 ID / 旧设备绑定码');
    final fields = find.byType(CupertinoTextField);
    await _bringIntoView(tester, fields.at(0));
    await tester.enterText(fields.at(0), 'old-device-01');
    await tester.pumpAndSettle();

    await _tapText(tester, '扫描附近设备');
    await _tapText(tester, 'SB-S3-0001');
    expect(find.text('已识别设备'), findsOneWidget);
    expect(find.text('sb-s3-0001'), findsOneWidget);

    // 识别结果优先于之前留在手动框里的旧 ID，按钮跳转必须使用已识别设备。
    await _tapText(tester, '设备已联网，直接认领');
    expect(find.text('claim:sb-s3-0001'), findsOneWidget);
  });

  testWidgets(
    'manual ID + legacy bind code still binds and continues to WiFi',
    (tester) async {
      final provisioner = FakeWifiProvisioner();
      final harness = await _pumpAddDevice(tester, provisioner: provisioner);

      await _tapText(tester, '手动输入设备 ID / 旧设备绑定码');
      final fields = find.byType(CupertinoTextField);
      await _bringIntoView(tester, fields.at(0));
      await tester.enterText(fields.at(0), 'old-01');
      await _bringIntoView(tester, fields.at(1));
      await tester.enterText(fields.at(1), '123456');
      await tester.pumpAndSettle();

      await _tapText(tester, '用绑定码绑定');
      expect(find.text('wifi:old-01::'), findsOneWidget);
      final bound = harness.container.read(deviceProvider);
      expect(bound.id, 'old-01');
      expect(bound.paired, isTrue);
    },
  );
}
