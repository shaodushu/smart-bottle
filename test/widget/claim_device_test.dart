import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:smart_bottle/screens/onboarding/claim_device_screen.dart';
import 'package:smart_bottle/theme/app_theme.dart';

import '../helpers/test_harness.dart';

Future<TestHarness> _pump(WidgetTester tester) async {
  final harness = await createHarness();
  addTearDown(harness.container.dispose);
  final router = GoRouter(
    initialLocation: '/add-device/claim?device=cam-0001',
    routes: [
      GoRoute(
        path: '/add-device/claim',
        builder: (context, state) => ClaimDeviceScreen(
          deviceId: state.uri.queryParameters['device'] ?? '',
        ),
      ),
      GoRoute(
        path: '/home',
        builder: (context, state) => const Text('home'),
      ),
      GoRoute(
        path: '/add-device/wifi',
        builder: (context, state) => const Text('wifi'),
      ),
      GoRoute(
        path: '/add-device',
        builder: (context, state) => const Text('add'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: harness.container,
      child: MaterialApp.router(theme: AppTheme.journal(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

void main() {
  testWidgets('claim sends code to the signed-in email then binds', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('发送认领码到 test@example.com'), findsOneWidget);
    await tester.tap(find.text('发送认领码到 test@example.com'));
    await tester.pumpAndSettle();

    expect(find.byType(CupertinoTextField), findsOneWidget);
    expect(find.textContaining('认领码已发送到账号邮箱'), findsOneWidget);

    await tester.enterText(find.byType(CupertinoTextField), '123456');
    await tester.tap(find.text('确认认领并绑定'));
    await tester.pumpAndSettle();

    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('claim validates the six digit code before binding', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('发送认领码到 test@example.com'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(CupertinoTextField), '12');
    await tester.tap(find.text('确认认领并绑定'));
    await tester.pumpAndSettle();

    expect(find.textContaining('请输入邮箱里的 6 位认领码'), findsOneWidget);
    expect(find.text('home'), findsNothing);
  });
}
