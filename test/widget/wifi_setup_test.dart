import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bottle/providers/wifi_provisioning_provider.dart';
import 'package:smart_bottle/router/app_router.dart';
import 'package:smart_bottle/screens/onboarding/wifi_setup_screen.dart';
import 'package:smart_bottle/services/ble/wifi_provisioner.dart';
import 'package:smart_bottle/theme/app_theme.dart';

import '../helpers/fake_wifi_provisioner.dart';
import '../helpers/test_harness.dart';

Future<TestHarness> _pump(
  WidgetTester tester,
  FakeWifiProvisioner provisioner, {
  VoidCallback? onWifiScan,
  String preferredBleId = '',
}) async {
  final harness = await createHarness(
    extraOverrides: [
      wifiProvisionerProvider.overrideWithValue(provisioner),
      wifiScanProvider.overrideWithValue(() async {
        onWifiScan?.call();
        return const [];
      }),
    ],
  );
  addTearDown(harness.container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: MaterialApp(
        theme: AppTheme.journal(),
        home: WifiSetupScreen(deviceId: 'test-01', preferredBleId: preferredBleId),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

void main() {
  const devices = [
    ProvisioningDevice(id: 'aa', name: 'SB-S3-0001', rssi: -40),
    ProvisioningDevice(id: 'bb', name: 'SB-S3-0002', rssi: -72),
  ];

  testWidgets('scan WiFi only on request', (tester) async {
    var scans = 0;
    await _pump(tester, FakeWifiProvisioner(devices: devices), onWifiScan: () => scans++);
    expect(scans, 0);
    final dropdown = find.text('选择附近的 WiFi');
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    expect(scans, 1);
  });

  testWidgets('lists nearby provisioning devices', (tester) async {
    await _pump(tester, FakeWifiProvisioner(devices: devices));

    expect(find.text('SB-S3-0001'), findsOneWidget);
    expect(find.text('SB-S3-0002'), findsOneWidget);
    expect(find.text('信号 -40 dBm'), findsOneWidget);
  });

  testWidgets('preferred BLE id is auto-selected on scan and rescan', (
    tester,
  ) async {
    final harness = await _pump(
      tester,
      FakeWifiProvisioner(devices: devices),
      preferredBleId: 'bb',
    );
    expect(
      harness.container.read(wifiProvisioningProvider).selected?.id,
      'bb',
    );

    // 用户手动改选后重新扫描：preferredBleId 仍命中时自动选回识别出的设备。
    await tester.tap(find.text('SB-S3-0001'));
    await tester.pumpAndSettle();
    expect(
      harness.container.read(wifiProvisioningProvider).selected?.id,
      'aa',
    );
    await tester.scrollUntilVisible(
      find.text('重新扫描'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('重新扫描'));
    await tester.pumpAndSettle();
    expect(
      harness.container.read(wifiProvisioningProvider).selected?.id,
      'bb',
    );
  });

  testWidgets('preferred BLE id miss keeps the first-device selection', (
    tester,
  ) async {
    final harness = await _pump(
      tester,
      FakeWifiProvisioner(devices: devices),
      preferredBleId: 'not-this-one',
    );
    expect(
      harness.container.read(wifiProvisioningProvider).selected?.id,
      'aa',
    );
  });

  testWidgets('router passes ble query as preferredBleId', (tester) async {
    final provisioner = FakeWifiProvisioner(devices: devices);
    final harness = await createHarness(
      wifiProvisioner: provisioner,
      extraOverrides: [
        wifiScanProvider.overrideWithValue(() async => const []),
      ],
    );
    addTearDown(harness.container.dispose);
    final router = createAppRouter(loggedIn: true);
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

    router.go('/add-device/wifi?device=sb-s3-0001&ble=bb&then=claim');
    await tester.pumpAndSettle();

    expect(find.text('连接设备 WiFi'), findsOneWidget);
    expect(provisioner.scanCalls, greaterThanOrEqualTo(1));
    expect(
      harness.container.read(wifiProvisioningProvider).selected?.id,
      'bb',
    );
  });

  testWidgets('empty scan offers a retry', (tester) async {
    await _pump(tester, FakeWifiProvisioner());

    expect(find.textContaining('没找到附近的设备'), findsOneWidget);
    expect(find.text('重新扫描'), findsOneWidget);
  });

  testWidgets('submit sends ssid/password and shows device error', (
    tester,
  ) async {
    final provisioner = FakeWifiProvisioner(
      devices: devices,
      provisionFailure: '写入 WiFi 失败，请靠近设备后重试',
    );
    await _pump(tester, provisioner);

    final fields = find.byType(CupertinoTextField);
    await tester.enterText(fields.at(0), 'Home');
    await tester.enterText(fields.at(1), 'pass1234');
    await tester.pump();

    await tester.scrollUntilVisible(
      find.text('写入设备并完成'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('写入设备并完成'));
    await tester.pumpAndSettle();

    expect(find.textContaining('写入 WiFi 失败'), findsOneWidget);
    expect(provisioner.calls, isEmpty);
  });
}
