import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bottle/models/app_settings.dart';
import 'package:smart_bottle/providers/device_provider.dart';
import 'package:smart_bottle/providers/drink_provider.dart';
import 'package:smart_bottle/utils/date_formats.dart';
import 'package:smart_bottle/utils/copywriting.dart';
import 'package:smart_bottle/widgets/app_scaffold.dart';

import '../helpers/test_harness.dart';
import 'package:smart_bottle/widgets/app_icon.dart';

Future<TestHarness> pumpApp(
  WidgetTester tester, {
  AppSettings? settings,
  Duration measureDelay = Duration.zero,
  bool paired = true,
  bool loggedIn = true,
}) async {
  final harness = await createHarness(
    settings: settings,
    measureDelay: measureDelay,
    paired: paired,
    loggedIn: loggedIn,
  );
  addTearDown(harness.container.dispose);
  await tester.pumpWidget(harness.app);
  await tester.pumpAndSettle();
  return harness;
}

void main() {
  testWidgets('first launch enters home instead of login or device binding', (
    tester,
  ) async {
    await pumpApp(
      tester,
      settings: const AppSettings(),
      paired: false,
      loggedIn: false,
    );
    expect(find.text('今日喝水'), findsOneWidget);
    expect(find.text('未绑定'), findsOneWidget);
    expect(find.text('欢迎回来'), findsNothing);
    expect(find.text('下一步：连接设备 WiFi'), findsNothing);
  });

  testWidgets('logged-in user without device still enters home', (
    tester,
  ) async {
    await pumpApp(
      tester,
      settings: const AppSettings(),
      paired: false,
      loggedIn: true,
    );
    expect(find.text('今日喝水'), findsOneWidget);
    expect(find.text('下一步：连接设备 WiFi'), findsNothing);
  });

  testWidgets('guest tapping add-device opens login and can go back', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpApp(
      tester,
      settings: const AppSettings(),
      paired: false,
      loggedIn: false,
    );
    await tester.tap(find.bySemanticsLabel('添加设备'));
    await tester.pumpAndSettle();
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.text('下一步：连接设备 WiFi'), findsNothing);

    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    expect(find.text('今日喝水'), findsOneWidget);
    expect(find.text('欢迎回来'), findsNothing);
    handle.dispose();
  });

  testWidgets('guest tapping account on settings opens login', (tester) async {
    await pumpApp(
      tester,
      settings: const AppSettings(),
      paired: false,
      loggedIn: false,
    );
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('未登录'), findsOneWidget);
    await tester.tap(find.text('未登录'));
    await tester.pumpAndSettle();
    expect(find.text('欢迎回来'), findsOneWidget);
  });

  testWidgets('home shows account data', (tester) async {
    await pumpApp(tester);
    expect(find.text('水质给我长脸，你和你的坐姿给我丢人。'), findsOneWidget);
    expect(find.text('看喝水记录'), findsOneWidget);
    expect(find.text('去查坐姿'), findsOneWidget);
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

  testWidgets('unbind clears device placeholder', (tester) async {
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
      find.text('还没有绑定设备 · 点这里添加'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('还没有绑定设备 · 点这里添加'), findsOneWidget);
    expect(find.textContaining('托盘 test-01'), findsNothing);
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

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('账号'), findsOneWidget);
    expect(find.text('提醒设置'), findsOneWidget);

    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    expect(find.text('今日喝水'), findsOneWidget);
  });

  testWidgets('reminder settings open on a second-level page', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();

    expect(find.text('开关'), findsNothing);
    await tester.tap(find.text('提醒设置'));
    await tester.pumpAndSettle();
    expect(find.text('开关'), findsOneWidget);
    expect(find.text('节奏'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('提醒设置'), findsOneWidget);
  });

  testWidgets('goal and data settings open on second-level pages', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('喝水目标'));
    await tester.pumpAndSettle();
    expect(find.text('每天喝几次'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('水质与保留'));
    await tester.pumpAndSettle();
    expect(find.text('低于算「好」'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('水质与保留'), findsOneWidget);
  });

  testWidgets('profile shows the assigned nickname and avatar only', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试用户'));
    await tester.pumpAndSettle();

    expect(find.text('个人资料'), findsOneWidget);
    expect(find.text('测试用户'), findsOneWidget);
    expect(find.text('test@example.com'), findsOneWidget);
    expect(find.text('🐳'), findsOneWidget);
    expect(find.textContaining('昵称和头像由系统随机分配'), findsOneWidget);

    // 昵称不可编辑，也不再提供密码相关入口。
    expect(find.text('昵称'), findsNothing);
    expect(find.text('重置密码'), findsNothing);
    expect(find.text('修改密码'), findsNothing);
    expect(find.text('获取验证码'), findsNothing);
  });

  testWidgets('home quick replies and info cards navigate', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('看喝水记录'));
    await tester.pumpAndSettle();
    expect(find.text('记录'), findsOneWidget);

    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('去查坐姿'));
    await tester.pumpAndSettle();
    expect(find.text('坐姿记录'), findsOneWidget);

    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('最近水质'));
    await tester.pumpAndSettle();
    expect(find.text('最近记录'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.textContaining('今天提醒过 2 次'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('今天提醒过 2 次'));
    await tester.pumpAndSettle();
    expect(find.text('账号'), findsOneWidget);
  });

  testWidgets('home has an add-device button', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);
    await tester.tap(find.bySemanticsLabel('添加设备'));
    await tester.pumpAndSettle();
    expect(find.text('下一步：连接设备 WiFi'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('drink bars label their real weekdays', (tester) async {
    final harness = await pumpApp(tester);
    await tester.tap(find.text('喝水'));
    await tester.pumpAndSettle();

    final days = harness.container.read(drinkProvider).days;
    final labels = [for (final day in days) formatWeekdayShort(day.date)];
    expect(labels.length, 7);
    for (final label in labels) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('home icon actions expose semantics and 44pt targets', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);

    expect(find.bySemanticsLabel('添加设备'), findsOneWidget);
    expect(
      tester.getSize(find.bySemanticsLabel('添加设备')).height,
      greaterThanOrEqualTo(44),
    );
    handle.dispose();
  });

  testWidgets('settings has no appearance switch', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('账号'), findsOneWidget);
    expect(find.text('外观'), findsNothing);
    expect(find.text('极简版'), findsNothing);
  });

  testWidgets('voice edit can go back with chevron and edge swipe', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('提醒设置'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('新建语音'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('新建语音'));
    await tester.pumpAndSettle();
    expect(find.text('保存'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('保存'), findsNothing);

    await tester.ensureVisible(find.text('新建语音'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建语音'));
    await tester.pumpAndSettle();
    expect(find.text('保存'), findsOneWidget);

    // iOS 左缘返回手势（测试窗口 800 宽，App 内容居中 430 宽）。
    final pageRect = tester.getRect(find.byType(AppPageScaffold));
    final gesture = await tester.startGesture(
      Offset(pageRect.left + 5, pageRect.center.dy),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(80, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(300, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('保存'), findsNothing);
  });

  testWidgets('drink left arrow shows empty state', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('喝水'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is AppIcon && w.name == AppIcons.chevronLeft,
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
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
}
