import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../config/api_config.dart';
import '../config/app_config.dart';
import '../models/voice.dart';
import '../providers/auth_provider.dart';
import '../providers/settings_provider.dart';
import '../screens/auth/forgot_password_screen.dart';
import '../screens/auth/login_screen.dart';
import '../screens/auth/register_screen.dart';
import '../screens/debug/state_preview_screen.dart';
import '../screens/device/device_screen.dart';
import '../screens/drink/drink_screen.dart';
import '../screens/home/home_screen.dart';
import '../screens/onboarding/add_device_screen.dart';
import '../screens/posture/posture_screen.dart';
import '../screens/profile/profile_screen.dart';
import '../screens/reminder/reminder_screen.dart';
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
  required bool requireLogin,
  required bool loggedIn,
  required String path,
  required bool onboardingCompleted,
}) {
  if (!requireLogin) return null;
  final onAuthPage = _authRoutes.contains(path);
  if (!loggedIn && !onAuthPage) return RoutePaths.login;
  if (loggedIn && onAuthPage) {
    return onboardingCompleted ? RoutePaths.home : RoutePaths.addDevice;
  }
  return null;
}

GoRouter createAppRouter({
  required bool onboardingCompleted,
  bool requireLogin = false,
  AuthGateListenable? authListenable,
}) {
  final initialLocation = _initialLocation(
    onboardingCompleted: onboardingCompleted,
    requireLogin: requireLogin,
  );
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: authListenable,
    redirect: (context, state) {
      if (authListenable == null) return null;
      return authRedirect(
        requireLogin: requireLogin,
        loggedIn: authListenable.isLoggedIn,
        path: state.uri.path,
        onboardingCompleted: onboardingCompleted,
      );
    },
    routes: [
      GoRoute(
        path: RoutePaths.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: RoutePaths.register,
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: RoutePaths.forgotPassword,
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: RoutePaths.profile,
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: RoutePaths.addDevice,
        builder: (context, state) => const AddDeviceScreen(),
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
                path: RoutePaths.remind,
                builder: (context, state) => const ReminderScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: RoutePaths.water,
        builder: (context, state) => WaterScreen(
          autostart: state.uri.queryParameters['autostart'] == '1',
        ),
      ),
      GoRoute(
        path: RoutePaths.voice,
        builder: (context, state) => VoiceEditScreen(
          scene: VoiceScene.fromName(state.uri.queryParameters['scene']),
        ),
      ),
      GoRoute(
        path: RoutePaths.device,
        builder: (context, state) => const DeviceScreen(),
      ),
      GoRoute(
        path: RoutePaths.settings,
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: RoutePaths.debugStates,
        builder: (context, state) => const StatePreviewScreen(),
      ),
    ],
  );
}

String _initialLocation({
  required bool onboardingCompleted,
  required bool requireLogin,
}) {
  // START_ROUTE 仅开发验收用；登录守卫仍会把它纠正到登录页。
  if (AppConfig.startRoute.isNotEmpty) return AppConfig.startRoute;
  if (requireLogin && !ApiConfig.useMock) return RoutePaths.login;
  return onboardingCompleted ? RoutePaths.home : RoutePaths.addDevice;
}

final routerProvider = Provider<GoRouter>((ref) {
  final onboardingCompleted =
      ref.read(settingsProvider).onboardingCompleted ||
      AppConfig.skipOnboarding;
  final requireLogin = !ApiConfig.useMock;
  final listenable = AuthGateListenable(
    isLoggedIn: requireLogin && ref.read(authGateProvider),
  );
  final sub = ref.listen<bool>(authGateProvider, (previous, next) {
    listenable.update(requireLogin && next);
  });
  ref.onDispose(() {
    sub.close();
    listenable.dispose();
  });
  return createAppRouter(
    onboardingCompleted: onboardingCompleted,
    requireLogin: requireLogin,
    authListenable: listenable,
  );
});
