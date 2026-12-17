import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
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
import 'package:smart_bottle/services/api/app_api_client.dart';
import 'package:smart_bottle/services/storage/local_store.dart';
import 'package:smart_bottle/theme/app_theme.dart';
import 'package:smart_bottle/widgets/app_button.dart';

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
  final notifier = AuthNotifier(store, client, initialState: const AuthState());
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
        theme: AppTheme.journal(),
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
  'user': {
    'id': 'user-1',
    'email': 'a@b.com',
    'display_name': '咕嘟咕嘟的柠檬',
    'avatar': '🐳',
  },
  'mqtt': null,
  'is_new_user': false,
};

void main() {
  testWidgets('login shows server error when the code is invalid', (
    tester,
  ) async {
    await _pumpAuthScreen(
      tester,
      const LoginScreen(),
      handler: (_) async => http.Response.bytes(
        utf8.encode(jsonEncode({'detail': '验证码无效或已过期'})),
        422,
      ),
    );

    await tester.enterText(find.byType(CupertinoTextField).at(0), 'a@b.com');
    await tester.enterText(find.byType(CupertinoTextField).at(1), '000000');
    await tester.tap(find.widgetWithText(AppButton, '登录'));
    await tester.pumpAndSettle();

    expect(find.text('验证码无效或已过期'), findsOneWidget);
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
        return http.Response.bytes(utf8.encode(jsonEncode(_authJson())), 200);
      },
    );

    await tester.tap(find.widgetWithText(AppButton, '登录'));
    await tester.pumpAndSettle();

    expect(requests, 0);
    expect(find.text('请填写邮箱'), findsOneWidget);
  });

  testWidgets('login requires an email code before submitting', (tester) async {
    var requests = 0;
    await _pumpAuthScreen(
      tester,
      const LoginScreen(),
      handler: (_) async {
        requests++;
        return http.Response.bytes(utf8.encode(jsonEncode(_authJson())), 200);
      },
    );

    await tester.enterText(find.byType(CupertinoTextField).at(0), 'a@b.com');
    await tester.tap(find.widgetWithText(AppButton, '登录'));
    await tester.pumpAndSettle();

    expect(requests, 0);
    expect(find.text('请填写邮箱验证码'), findsOneWidget);
  });

  testWidgets('the send-code action requests a login code', (tester) async {
    final paths = <String>[];
    await _pumpAuthScreen(
      tester,
      const LoginScreen(),
      handler: (request) async {
        paths.add(request.url.path);
        return http.Response.bytes(
          utf8.encode(jsonEncode({'expires_in_seconds': 600})),
          200,
        );
      },
    );

    await tester.enterText(find.byType(CupertinoTextField).at(0), 'a@b.com');
    await tester.tap(find.text('获取验证码'));
    await tester.pumpAndSettle();

    expect(paths, ['/api/v1/app/auth/email-code']);
  });

  testWidgets('sending the code does not put the login button in busy state', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    await _pumpAuthScreen(
      tester,
      const LoginScreen(),
      handler: (_) => pending.future,
    );

    await tester.enterText(find.byType(CupertinoTextField).at(0), 'a@b.com');
    await tester.tap(find.text('获取验证码'));
    await tester.pump();

    expect(find.text('发送中…'), findsOneWidget);
    expect(find.text('正在登录…'), findsNothing);
    expect(find.widgetWithText(AppButton, '登录'), findsOneWidget);

    pending.complete(
      http.Response.bytes(
        utf8.encode(jsonEncode({'expires_in_seconds': 600})),
        200,
      ),
    );
    await tester.pumpAndSettle();
  });
}
