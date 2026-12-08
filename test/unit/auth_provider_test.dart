import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_bottle/models/auth.dart';
import 'package:smart_bottle/models/device.dart';
import 'package:smart_bottle/providers/auth_provider.dart';
import 'package:smart_bottle/router/app_router.dart';
import 'package:smart_bottle/router/route_paths.dart';
import 'package:smart_bottle/services/api/app_api_client.dart';
import 'package:smart_bottle/services/storage/local_store.dart';

const _mqtt = {
  'url': 'ws://host/mqtt',
  'username': 'user-1',
  'password': 'pass-1',
  'topic_prefix': 'smartbottle/v1/app/u/user-1',
};

Map<String, dynamic> _authJson({String token = 'tok-1'}) => {
  'token': token,
  'expires_at': '2099-01-01T00:00:00Z',
  'user': {'id': 'user-1', 'email': 'a@b.com', 'display_name': '小鱼'},
  'mqtt': _mqtt,
};

Future<LocalStore> _emptyStore() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return LocalStore(prefs);
}

AuthNotifier _notifier(
  LocalStore store,
  Future<http.Response> Function(http.Request request) handler, {
  void Function(String token)? onTokenChanged,
}) {
  final client = AppApiClient(
    baseUrl: 'http://test/api/v1',
    client: MockClient(handler),
  );
  return AuthNotifier(
    store,
    client,
    onTokenChanged: onTokenChanged,
    initialState: const AuthState(),
  );
}

http.Response _json(Object body, int status) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

void main() {
  group('AuthSession', () {
    test('JSON roundtrip keeps user and mqtt credentials', () {
      final session = AuthSession.fromJson(_authJson());
      expect(session.token, 'tok-1');
      expect(session.user.email, 'a@b.com');
      expect(session.mqtt?.topicPrefix, 'smartbottle/v1/app/u/user-1');
      expect(session.mqtt?.isUsable, isTrue);

      final again = AuthSession.fromJson(session.toJson());
      expect(again.user.displayName, '小鱼');
      expect(again.mqtt?.username, 'user-1');
      expect(again.expiresAt, isNotNull);
    });

    test('missing mqtt parses to null (REST-only mode)', () {
      final json = _authJson()..remove('mqtt');
      expect(AuthSession.fromJson(json).mqtt, isNull);
    });
  });

  group('LocalStore auth', () {
    test('save then load returns the session', () async {
      final store = await _emptyStore();
      await store.saveAuth(AuthSession.fromJson(_authJson()));
      expect(store.loadAuth()?.token, 'tok-1');
    });

    test('expired or empty session is treated as logged out', () async {
      final store = await _emptyStore();
      final expired = AuthSession(
        token: 'tok-1',
        expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
        user: AuthUser.demo,
      );
      await store.saveAuth(expired);
      expect(store.loadAuth(), isNull);
    });
  });

  group('AuthNotifier', () {
    test('login stores session, sets token, reports success', () async {
      final store = await _emptyStore();
      final tokens = <String>[];
      late http.Request seen;
      final notifier = _notifier(store, (request) async {
        seen = request;
        return _json(_authJson(), 200);
      }, onTokenChanged: tokens.add);

      final error = await notifier.login('a@b.com', 'password123');

      expect(error, isNull);
      expect(seen.url.path, '/api/v1/app/auth/login');
      expect(notifier.state.isLoggedIn, isTrue);
      expect(notifier.state.user?.email, 'a@b.com');
      expect(notifier.state.mqtt?.password, 'pass-1');
      expect(tokens, ['tok-1']);
      expect(store.loadAuth()?.token, 'tok-1');
    });

    test('login failure surfaces server detail and stays logged out', () async {
      final store = await _emptyStore();
      final notifier = _notifier(
        store,
        (_) async => _json({'detail': '邮箱或密码错误'}, 401),
      );

      final error = await notifier.login('a@b.com', 'bad');

      expect(error, '邮箱或密码错误');
      expect(notifier.state.isLoggedIn, isFalse);
      expect(notifier.state.busy, isFalse);
      expect(store.loadAuth(), isNull);
    });

    test('register sends code and display name', () async {
      final store = await _emptyStore();
      late Map<String, dynamic> body;
      final notifier = _notifier(store, (request) async {
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return _json(_authJson(), 201);
      });

      final error = await notifier.register(
        email: 'a@b.com',
        code: '123456',
        password: 'password123',
        displayName: '小鱼',
      );

      expect(error, isNull);
      expect(body['code'], '123456');
      expect(body['display_name'], '小鱼');
      expect(notifier.state.isLoggedIn, isTrue);
    });

    test('changePassword accepts rotated mqtt credentials', () async {
      final store = await _emptyStore();
      final notifier = _notifier(store, (request) async {
        if (request.url.path.endsWith('/password')) {
          return _json({
            'mqtt': {..._mqtt, 'password': 'pass-2'},
          }, 200);
        }
        return _json(_authJson(), 200);
      });
      await notifier.login('a@b.com', 'password123');

      final error = await notifier.changePassword('password123', 'password456');

      expect(error, isNull);
      expect(notifier.state.mqtt?.password, 'pass-2');
      expect(notifier.state.session?.token, 'tok-1');
    });

    test('logout clears local data even when the server call fails', () async {
      final store = await _emptyStore();
      final notifier = _notifier(store, (request) async {
        if (request.url.path.endsWith('/logout')) {
          return http.Response('', 500);
        }
        return _json(_authJson(), 200);
      });
      await notifier.login('a@b.com', 'password123');
      await store.saveDevice(Device.demo.copyWith(id: 'sim-dock-01'));
      expect(store.loadDevice(), isNotNull);

      await notifier.logout();

      expect(notifier.state.isLoggedIn, isFalse);
      expect(store.loadAuth(), isNull);
      expect(store.loadDevice(), isNull);
    });

    test('logout clears session and token', () async {
      final store = await _emptyStore();
      final tokens = <String>[];
      final notifier = _notifier(store, (request) async {
        if (request.url.path.endsWith('/logout')) {
          return http.Response('', 204);
        }
        return _json(_authJson(), 200);
      }, onTokenChanged: tokens.add);
      await notifier.login('a@b.com', 'password123');

      await notifier.logout();

      expect(notifier.state.isLoggedIn, isFalse);
      expect(store.loadAuth(), isNull);
      expect(tokens.last, '');
    });

    test('handleUnauthorized drops a stale session', () async {
      final store = await _emptyStore();
      final notifier = _notifier(
        store,
        (_) async => _json(_authJson(), 200),
      );
      await notifier.login('a@b.com', 'password123');

      await notifier.handleUnauthorized();

      expect(notifier.state.isLoggedIn, isFalse);
      expect(store.loadAuth(), isNull);
    });
  });

  group('auth router guard', () {
    test('anonymous users are redirected to login', () {
      expect(
        authRedirect(
          requireLogin: true,
          loggedIn: false,
          path: RoutePaths.home,
          onboardingCompleted: true,
        ),
        RoutePaths.login,
      );
      // 登录/注册/找回密码页放行。
      for (final path in [
        RoutePaths.login,
        RoutePaths.register,
        RoutePaths.forgotPassword,
      ]) {
        expect(
          authRedirect(
            requireLogin: true,
            loggedIn: false,
            path: path,
            onboardingCompleted: true,
          ),
          isNull,
        );
      }
    });

    test('logged-in users on /login go home or add device', () {
      expect(
        authRedirect(
          requireLogin: true,
          loggedIn: true,
          path: RoutePaths.login,
          onboardingCompleted: true,
        ),
        RoutePaths.home,
      );
      expect(
        authRedirect(
          requireLogin: true,
          loggedIn: true,
          path: RoutePaths.register,
          onboardingCompleted: false,
        ),
        RoutePaths.addDevice,
      );
      expect(
        authRedirect(
          requireLogin: true,
          loggedIn: true,
          path: RoutePaths.profile,
          onboardingCompleted: true,
        ),
        isNull,
      );
    });

    test('guard is inert in mock mode', () {
      expect(
        authRedirect(
          requireLogin: false,
          loggedIn: false,
          path: RoutePaths.home,
          onboardingCompleted: true,
        ),
        isNull,
      );
    });
  });
}
