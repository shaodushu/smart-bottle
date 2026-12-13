import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/voice.dart';
import '../providers/auth_provider.dart';
import '../providers/settings_provider.dart';
import '../screens/auth/forgot_password_screen.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/register_screen.dart';
import '../screens/device/device_screen.dart';
import '../screens/drink/drink_screen.dart';
import '../screens/home/home_screen.dart';
import '../screens/onboarding/add_device_screen.dart';
import '../screens/posture/posture_screen.dart';
import '../screens/profile/nickname_edit_screen.dart';
import '../screens/profile/profile_screen.dart';
import '../screens/profile/reset_password_screen.dart';
import '../screens/settings/data_settings_screen.dart';
import '../screens/settings/goal_settings_screen.dart';
import '../screens/settings/reminder_settings_screen.dart';
import '../screens/settings/settings_screen.dart';
import '../screens/shell/app_shell.dart';
import '../screens/voice/voice_edit_screen.dart';
import '../screens/water/water_screen.dart';
import 'route_paths.dart';

/// 未登录时只允许访问这些路由。
const _authRoutes = {
  RoutePaths.login,
  RoutePaths.register,
  RoutePaths.forgotPassword,
};

/// go_router 的 refreshListenable 适配：登录态翻转时通知路由重算重定向。
class AuthGateListenable extends ChangeNotifier {
  AuthGateListenable({this.isLoggedIn = false});

  bool isLoggedIn;

  void update(bool value) {
    if (isLoggedIn == value) return;
    isLoggedIn = value;
    notifyListeners();
  }
}

/// 登录守卫的重定向规则。
///
/// 独立成纯函数，是为了能在单测里不依赖 widget 树直接验证；
/// [createAppRouter] 的 redirect 只是把当前状态转进来。
String? authRedirect({
  required bool loggedIn,
  required String path,
  required bool onboardingCompleted,
}) {
  final onAuthPage = _authRoutes.contains(path);
  if (!loggedIn && !onAuthPage) return RoutePaths.login;
  if (loggedIn && onAuthPage) {
    return onboardingCompleted ? RoutePaths.home : RoutePaths.addDevice;
  }
  return null;
}

GoRouter createAppRouter({
  required bool onboardingCompleted,
  bool loggedIn = false,
  AuthGateListenable? authListenable,
}) {
  final initialLocation = loggedIn
      ? (onboardingCompleted ? RoutePaths.home : RoutePaths.addDevice)
      : RoutePaths.login;
  // 用 CupertinoPage 而不是 MaterialPage：圆角转场之外，还带 iOS 的原生
  // 左缘滑动返回手势（MaterialPage 即使套 Cupertino 转场也没有手势）。
  Page<void> cupertinoPage(GoRouterState state, Widget child) =>
      CupertinoPage<void>(key: state.pageKey, child: child);
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: authListenable,
    redirect: (context, state) {
      if (authListenable == null) return null;
      return authRedirect(
        loggedIn: authListenable.isLoggedIn,
        path: state.uri.path,
        onboardingCompleted: onboardingCompleted,
      );
    },
    routes: [
      GoRoute(
        path: RoutePaths.login,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const LoginScreen()),
      ),
      GoRoute(
        path: RoutePaths.register,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const RegisterScreen()),
      ),
      GoRoute(
        path: RoutePaths.forgotPassword,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const ForgotPasswordScreen()),
      ),
      GoRoute(
        path: RoutePaths.profile,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const ProfileScreen()),
      ),
      GoRoute(
        path: RoutePaths.nickname,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const NicknameEditScreen()),
      ),
      GoRoute(
        path: RoutePaths.resetPassword,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const ResetPasswordScreen()),
      ),
      GoRoute(
        path: RoutePaths.addDevice,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const AddDeviceScreen()),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.home,
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.drink,
                builder: (context, state) => const DrinkScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.posture,
                builder: (context, state) => const PostureScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.settings,
                builder: (context, state) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: RoutePaths.water,
        pageBuilder: (context, state) => cupertinoPage(
          state,
          WaterScreen(autostart: state.uri.queryParameters['autostart'] == '1'),
        ),
      ),
      GoRoute(
        path: RoutePaths.voice,
        pageBuilder: (context, state) => cupertinoPage(
          state,
          VoiceEditScreen(
            scene: VoiceScene.fromName(state.uri.queryParameters['scene']),
          ),
        ),
      ),
      GoRoute(
        path: RoutePaths.reminders,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const ReminderSettingsScreen()),
      ),
      GoRoute(
        path: RoutePaths.goal,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const GoalSettingsScreen()),
      ),
      GoRoute(
        path: RoutePaths.dataSettings,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const DataSettingsScreen()),
      ),
      GoRoute(
        path: RoutePaths.device,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const DeviceScreen()),
      ),
    ],
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  final onboardingCompleted = ref.read(settingsProvider).onboardingCompleted;
  final loggedIn = ref.read(authGateProvider);
  final listenable = AuthGateListenable(isLoggedIn: loggedIn);
  final sub = ref.listen<bool>(authGateProvider, (previous, next) {
    listenable.update(next);
  });
  ref.onDispose(() {
    sub.close();
    listenable.dispose();
  });
  return createAppRouter(
    onboardingCompleted: onboardingCompleted,
    loggedIn: loggedIn,
    authListenable: listenable,
  );
});
