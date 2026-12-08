import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_bottle/providers/auth_provider.dart';
import 'package:smart_bottle/providers/dependency_providers.dart';
import 'package:smart_bottle/screens/auth/login_screen.dart';
import 'package:smart_bottle/screens/auth/register_screen.dart';
import 'package:smart_bottle/services/api/app_api_client.dart';
import 'package:smart_bottle/services/storage/local_store.dart';
import 'package:smart_bottle/theme/app_theme.dart';
import 'package:smart_bottle/widgets/app_button.dart';
import 'package:smart_bottle/theme/app_design_mode.dart';

Future<void> _pumpAuthScreen(
  WidgetTester tester,
  Widget screen, {
  required Future<http.Response> Function(http.Request request) handler,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final store = LocalStore(prefs);
  final client = AppApiClient(
    baseUrl: 'http://test/api/v1',
    client: MockClient(handler),
  );
  final notifier = AuthNotifier(
    store,
    client,
    initialState: const AuthState(),
  );
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authProvider.overrideWith((ref) => notifier),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.forMode(AppDesignMode.vibe),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: screen,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> _authJson() => {
  'token': 'tok-1',
  'user': {'id': 'user-1', 'email': 'a@b.com', 'display_name': '小鱼'},
  'mqtt': null,
};

void main() {
  testWidgets('login shows server error when credentials are wrong', (
    tester,
  ) async {
    await _pumpAuthScreen(
      tester,
      const LoginScreen(),
      handler: (_) async => http.Response.bytes(
        utf8.encode(jsonEncode({'detail': '邮箱或密码错误'})),
        401,
      ),
    );

    await tester.enterText(find.byType(TextField).at(0), 'a@b.com');
    await tester.enterText(find.byType(TextField).at(1), 'wrong-password');
    await tester.tap(find.widgetWithText(AppButton, '登录'));
    await tester.pumpAndSettle();

    expect(find.text('邮箱或密码错误'), findsOneWidget);
  });

  testWidgets('login validates empty fields before calling the API', (
    tester,
  ) async {
    var requests = 0;
    await _pumpAuthScreen(
      tester,
      const LoginScreen(),
      handler: (_) async {
        requests++;
        return http.Response.bytes(
          utf8.encode(jsonEncode(_authJson())),
          200,
        );
      },
    );

    await tester.tap(find.widgetWithText(AppButton, '登录'));
    await tester.pumpAndSettle();

    expect(requests, 0);
    expect(find.text('请填写有效邮箱'), findsOneWidget);
  });

  testWidgets('register requires an email code before submitting', (
    tester,
  ) async {
    var requests = 0;
    await _pumpAuthScreen(
      tester,
      const RegisterScreen(),
      handler: (_) async {
        requests++;
        return http.Response.bytes(
          utf8.encode(jsonEncode(_authJson())),
          200,
        );
      },
    );

    await tester.enterText(find.byType(TextField).at(0), 'a@b.com');
    await tester.enterText(find.byType(TextField).at(2), 'password123');
    await tester.enterText(find.byType(TextField).at(3), 'password123');
    await tester.tap(find.widgetWithText(AppButton, '注册并登录'));
    await tester.pumpAndSettle();

    expect(requests, 0);
    expect(find.text('请填写邮箱验证码'), findsOneWidget);
  });
}
