import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bottle/models/device.dart';

import '../helpers/fake_seed.dart';
import '../helpers/test_harness.dart';

Future<void> _openDevicePage(WidgetTester tester) async {
  await tester.tap(find.text('我的'));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text('我的设备'),
    220,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.text('我的设备'));
  await tester.pumpAndSettle();
}

Future<TestHarness> _pumpApp(WidgetTester tester, {Device? device}) async {
  final harness = await createHarness(device: device);
  addTearDown(harness.container.dispose);
  await tester.pumpWidget(harness.app);
  await tester.pumpAndSettle();
  return harness;
}

void main() {
  testWidgets('device page shows hardware model, firmware and bound camera', (
    tester,
  ) async {
    await _pumpApp(tester, device: FakeSeed.cameraDevice);
    await _openDevicePage(tester);

    // 型号可读名称 + 主设备固件版本。
    expect(find.text('型号 智能水杯 v2 · 固件 v2.0.1'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('局域网地址'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // 独立摄像头区域：名称 / 在线 / 固件 / IP。
    expect(find.text('SB-CAM-01'), findsOneWidget);
    expect(find.text('独立摄像头 · 固件 v0.1.0 · IP 192.168.3.50'), findsOneWidget);
    expect(find.text('在线'), findsOneWidget);
    expect(find.text('同 Wi-Fi 下直连独立摄像头查看实时画面'), findsOneWidget);
    expect(find.text('局域网地址'), findsOneWidget);
  });

  testWidgets('device page keeps camera section unchanged without camera', (
    tester,
  ) async {
    await _pumpApp(tester);
    await _openDevicePage(tester);

    // 默认夹具是旧一体板 smart-bottle-s3，未关联独立摄像头。
    expect(find.text('型号 智能水杯 v1 · 固件 v1.0.9'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('局域网地址'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('同 Wi-Fi 下直连摄像头查看实时画面'), findsOneWidget);
    expect(find.text('局域网地址'), findsOneWidget);
    expect(find.text('独立摄像头'), findsNothing);
    expect(find.textContaining('SB-CAM-01'), findsNothing);
    expect(find.textContaining('IP 192.168.3.50'), findsNothing);
  });
}
