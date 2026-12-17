import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bottle/providers/wifi_provisioning_provider.dart';
import 'package:smart_bottle/screens/onboarding/wifi_setup_screen.dart';
import 'package:smart_bottle/services/ble/wifi_provisioner.dart';
import 'package:smart_bottle/theme/app_theme.dart';

import '../helpers/fake_wifi_provisioner.dart';
import '../helpers/test_harness.dart';

Future<TestHarness> _pump(
  WidgetTester tester,
  FakeWifiProvisioner provisioner,
) async {
  final harness = await createHarness(
    extraOverrides: [wifiProvisionerProvider.overrideWithValue(provisioner)],
  );
  addTearDown(harness.container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: MaterialApp(
        theme: AppTheme.journal(),
        home: const WifiSetupScreen(deviceId: 'test-01'),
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

  testWidgets('lists nearby provisioning devices', (tester) async {
    await _pump(tester, FakeWifiProvisioner(devices: devices));

    expect(find.text('SB-S3-0001'), findsOneWidget);
    expect(find.text('SB-S3-0002'), findsOneWidget);
    expect(find.text('信号 -40 dBm'), findsOneWidget);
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
