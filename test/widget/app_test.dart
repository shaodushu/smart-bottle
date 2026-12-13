import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bottle/models/app_settings.dart';
import 'package:smart_bottle/providers/debug_provider.dart';
import 'package:smart_bottle/providers/device_provider.dart';
import 'package:smart_bottle/theme/app_tokens.dart';
import 'package:smart_bottle/utils/copywriting.dart';

import '../helpers/test_harness.dart';

Future<TestHarness> pumpApp(
  WidgetTester tester, {
  AppSettings? settings,
  Duration measureDelay = Duration.zero,
}) async {
  final harness = await createHarness(
    settings: settings,
    measureDelay: measureDelay,
  );
  addTearDown(harness.container.dispose);
  await tester.pumpWidget(harness.app);
  await tester.pumpAndSettle();
  return harness;
}

void main() {
  testWidgets('first launch goes to add device', (tester) async {
    await pumpApp(tester, settings: const AppSettings());
    expect(find.text('添加设备'), findsOneWidget);
    expect(find.text('跳过，先看演示数据'), findsOneWidget);
  });

  testWidgets('home shows prototype mock data', (tester) async {
    await pumpApp(tester);
    expect(find.text('水质给我长脸，你和你的坐姿给我丢人。'), findsOneWidget);
    expect(find.text('这就去喝'), findsOneWidget);
    expect(find.text('坐直一点'), findsOneWidget);
    expect(find.text('今日喝水'), findsOneWidget);
    expect(find.textContaining('470 ml'), findsOneWidget);
    expect(find.text('79'), findsOneWidget);
    expect(find.textContaining('抽查 7 次'), findsOneWidget);
    expect(find.text('138'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('今天提醒过 2 次'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('今天提醒过 2 次'), findsOneWidget);
    expect(find.textContaining('下次 15:00'), findsOneWidget);
  });

  testWidgets('unbind clears demo device placeholder', (tester) async {
    final harness = await pumpApp(tester);
    await harness.container.read(deviceProvider.notifier).unbind();
    await tester.pumpAndSettle();
    final device = harness.container.read(deviceProvider);
    expect(device.paired, isFalse);
    expect(device.name, '未绑定设备');
    expect(device.weightG, 0);
    expect(device.ssid, isEmpty);
  });

  testWidgets('home after unbind shows unbound state', (tester) async {
    final harness = await pumpApp(tester);
    await harness.container.read(deviceProvider.notifier).unbind();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('还没有绑定设备 · 去「设备」页添加'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('还没有绑定设备 · 去「设备」页添加'), findsOneWidget);
    expect(find.textContaining('托盘 demo-01'), findsNothing);
  });

  testWidgets('four tabs switch and keep working', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('喝水'));
    await tester.pumpAndSettle();
    expect(find.text('记录'), findsOneWidget);
    expect(find.text('4 次 · 470 ml'), findsOneWidget);

    await tester.tap(find.text('坐姿'));
    await tester.pumpAndSettle();
    expect(find.text('坐姿记录'), findsOneWidget);
    expect(find.text('今天抽查'), findsOneWidget);

    await tester.tap(find.text('提醒'));
    await tester.pumpAndSettle();
    expect(find.text('场景'), findsOneWidget);

    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    expect(find.text('今日喝水'), findsOneWidget);
  });

  testWidgets('home quick replies and info cards navigate', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('这就去喝'));
    await tester.pumpAndSettle();
    expect(find.text('记录'), findsOneWidget);

    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('坐直一点'));
    await tester.pumpAndSettle();
    expect(find.text('坐姿记录'), findsOneWidget);

    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('最近水质'));
    await tester.pumpAndSettle();
    expect(find.text('最近记录'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.textContaining('今天提醒过 2 次'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.textContaining('今天提醒过 2 次'));
    await tester.pumpAndSettle();
    expect(find.text('场景'), findsOneWidget);
  });

  testWidgets('settings switches to minimal without leaving page', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);

    await tester.tap(find.text('极简版'));
    await tester.pumpAndSettle();

    final context = tester.element(find.text('设置'));
    expect(Theme.of(context).extension<AppTokens>()!.isMinimal, isTrue);
  });

  testWidgets('drink left arrow shows empty state', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('喝水'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text(Copywriting.drinkEmptyTitle), findsOneWidget);
  });

  testWidgets('water measure shows measuring then result', (tester) async {
    await pumpApp(tester, measureDelay: const Duration(seconds: 1));
    await tester.scrollUntilVisible(
      find.text('测一次水质'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('测一次水质'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('测量中…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('再测一次'), findsOneWidget);
  });

  testWidgets('water timeout path', (tester) async {
    final harness = await pumpApp(tester);
    harness.container
        .read(debugProvider.notifier)
        .setMeasureFailure(timeout: true, invalid: false);

    await tester.scrollUntilVisible(
      find.text('测一次水质'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('测一次水质'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('测量中…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('设备没有响应'), findsOneWidget);
  });

  testWidgets('provisioning failure keeps form and offers retry', (
    tester,
  ) async {
    final harness = await pumpApp(tester, settings: const AppSettings());
    harness.container.read(debugProvider.notifier).setForcePairingFailure(true);

    await tester.enterText(find.byType(TextField).last, 'password123');
    await tester.tap(find.text('连接设备'));
    await tester.pump();
    expect(find.text('正在连接…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('重试连接'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('让设备重新进入配网'), findsOneWidget);
    final ssidField = tester.widget<TextField>(find.byType(TextField).first);
    expect(ssidField.controller?.text, 'WangHome');
    final passwordField = tester.widget<TextField>(find.byType(TextField).last);
    expect(passwordField.controller?.text, 'password123');
  });

  testWidgets('voice review failure keeps text', (tester) async {
    final harness = await pumpApp(tester);
    await tester.tap(find.text('提醒'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('新建语音'), 300);
    await tester.tap(find.text('新建语音'));
    await tester.pumpAndSettle();
    expect(find.text('新建语音'), findsOneWidget);

    harness.container
        .read(debugProvider.notifier)
        .setForceVoiceReviewFailure(true);

    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.textContaining('没通过内容审核'), findsOneWidget);
    final textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.controller?.text, contains('你已经两小时没喝水了'));
  });
}
