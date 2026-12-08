import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/api_config.dart';
import '../models/auth.dart';
import '../services/api/app_api_client.dart';
import '../services/storage/local_store.dart';
import 'dependency_providers.dart';

/// 账号状态：当前会话 + 正在请求 + 最近一次错误。
@immutable
class AuthState {
  const AuthState({this.session, this.busy = false, this.error});

  final AuthSession? session;
  final bool busy;
  final String? error;

  bool get isLoggedIn => session != null;
  AuthUser? get user => session?.user;
  MqttCredentials? get mqtt => session?.mqtt;

  AuthState copyWith({
    AuthSession? session,
    bool? busy,
    String? error,
    bool clearSession = false,
    bool clearError = false,
  }) {
    return AuthState(
      session: clearSession ? null : (session ?? this.session),
      busy: busy ?? this.busy,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier(
    this._store,
    this._client, {
    this.onTokenChanged,
    AuthState? initialState,
  }) : super(initialState ?? _initialState(_store)) {
    _client.token = state.session?.token ?? '';
  }

  final LocalStore _store;
  final AppApiClient _client;

  /// token 变化回调：provider 用它同步 [authTokenProvider]。
  final void Function(String token)? onTokenChanged;

  static AuthState _initialState(LocalStore store) {
    if (ApiConfig.useMock) {
      // 演示模式自动登录，保持原有演示与 widget 测试路径不变。
      return const AuthState(
        session: AuthSession(token: 'mock-token', user: AuthUser.demo),
      );
    }
    return AuthState(session: store.loadAuth());
  }

  /// 返回错误文案；null 表示成功。
  Future<String?> login(String email, String password) {
    return _run(() async {
      final session = await _client.login(email.trim(), password);
      await _accept(session);
    });
  }

  Future<String?> register({
    required String email,
    required String code,
    required String password,
    String displayName = '',
  }) {
    return _run(() async {
      final session = await _client.register(
        email: email.trim(),
        code: code.trim(),
        password: password,
        displayName: displayName.trim(),
      );
      await _accept(session);
    });
  }

  Future<String?> sendCode(String email, String purpose) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      await _client.requestEmailCode(email.trim(), purpose);
      state = state.copyWith(busy: false);
      return null;
    } on AppApiException catch (error) {
      state = state.copyWith(busy: false, error: error.message);
      return error.message;
    } catch (_) {
      const message = '验证码发送失败，检查网络后重试';
      state = state.copyWith(busy: false, error: message);
      return message;
    }
  }

  Future<String?> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final error = await _run(() async {
      await _client.resetPassword(
        email: email.trim(),
        code: code.trim(),
        newPassword: newPassword,
      );
    });
    if (error != null) return error;
    // 重置成功后服务端撤销了全部会话，本地也一并退出。
    await _clearLocalSession();
    return null;
  }

  Future<String?> changePassword(String oldPassword, String newPassword) async {
    final current = state.session;
    if (current == null) return '请先登录';
    state = state.copyWith(busy: true, clearError: true);
    try {
      final mqtt = await _client.changePassword(oldPassword, newPassword);
      final next = current.copyWith(mqtt: mqtt);
      await _accept(next);
      return null;
    } on AppApiException catch (error) {
      state = state.copyWith(busy: false, error: error.message);
      return error.message;
    } catch (_) {
      const message = '修改密码失败，检查网络后重试';
      state = state.copyWith(busy: false, error: message);
      return message;
    }
  }

  Future<String?> updateProfile(String displayName) async {
    final current = state.session;
    if (current == null) return '请先登录';
    try {
      final refreshed = await _client.updateProfile(displayName.trim());
      await _accept(
        current.copyWith(user: refreshed.user, mqtt: refreshed.mqtt),
      );
      return null;
    } on AppApiException catch (error) {
      return error.message;
    } catch (_) {
      return '保存失败，检查网络后重试';
    }
  }

  /// 启动或回到前台时刷新用户信息；失败静默，401 由客户端统一处理。
  Future<void> refreshMe() async {
    final current = state.session;
    if (current == null || ApiConfig.useMock) return;
    try {
      final refreshed = await _client.me();
      await _accept(
        current.copyWith(user: refreshed.user, mqtt: refreshed.mqtt),
      );
    } catch (_) {
      // 静默失败：网络问题不打断使用。
    }
  }

  Future<void> logout() async {
    if (!ApiConfig.useMock) {
      try {
        await _client.logout();
      } catch (_) {
        // 会话可能已失效，本地照常退出。
      }
    }
    await _clearLocalSession();
  }

  /// API 返回 401（token 过期 / 会话被撤销 / 账号被禁用）：清本地并回登录页。
  Future<void> handleUnauthorized() async {
    if (!state.isLoggedIn) return;
    await _clearLocalSession();
  }

  Future<void> _accept(AuthSession session) async {
    await _store.saveAuth(session);
    _client.token = session.token;
    onTokenChanged?.call(session.token);
    state = AuthState(session: session);
  }

  Future<void> _clearLocalSession() async {
    await _store.clearUserData();
    _client.token = '';
    onTokenChanged?.call('');
    state = const AuthState();
  }

  Future<String?> _run(Future<void> Function() action) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      await action();
      state = state.copyWith(busy: false, clearError: true);
      return null;
    } on AppApiException catch (error) {
      state = state.copyWith(busy: false, error: error.message);
      return error.message;
    } catch (_) {
      const message = '请求失败，检查网络后重试';
      state = state.copyWith(busy: false, error: message);
      return message;
    }
  }
}

/// 路由只关心“是否已登录”，单独 select 避免 error/busy 变化触发重建。
final Provider<bool> authGateProvider = Provider<bool>((ref) {
  return ref.watch(authProvider.select((state) => state.isLoggedIn));
});

final StateNotifierProvider<AuthNotifier, AuthState> authProvider =
    StateNotifierProvider<AuthNotifier, AuthState>((ref) {
      final store = ref.watch(localStoreProvider);
      final client = ref.watch(apiClientProvider);
      client.onUnauthorized = () {
        // fire-and-forget：客户端在请求路径里，不能 await。
        ref.read(authProvider.notifier).handleUnauthorized();
      };
      final notifier = AuthNotifier(
        store,
        client,
        onTokenChanged: (token) {
          ref.read(authTokenProvider.notifier).state = token;
        },
      );
      return notifier;
    });
