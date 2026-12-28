import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/voice.dart';
import '../providers/auth_provider.dart';
import '../screens/auth/login_screen.dart';
import '../screens/device/device_screen.dart';
import '../screens/drink/drink_screen.dart';
import '../screens/home/home_screen.dart';
import '../screens/onboarding/add_device_screen.dart';
import '../screens/onboarding/claim_device_screen.dart';
import '../screens/onboarding/wifi_setup_screen.dart';
import '../screens/posture/posture_screen.dart';
import '../screens/profile/profile_screen.dart';
import '../screens/settings/data_settings_screen.dart';
import '../screens/settings/goal_settings_screen.dart';
import '../screens/settings/reminder_settings_screen.dart';
import '../screens/settings/settings_screen.dart';
import '../screens/shell/app_shell.dart';
import '../screens/voice/voice_edit_screen.dart';
import '../screens/water/water_screen.dart';
import 'route_paths.dart';

/// 需要登录才能进入的路由（含子路由，例如 `/add-device/wifi`）。
const _authRequiredPrefixes = [RoutePaths.addDevice, RoutePaths.profile];

bool _requiresLogin(String path) {
  return _authRequiredPrefixes.any(
    (prefix) => path == prefix || path.startsWith('$prefix/'),
  );
}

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
/// 启动一律先进入首页，游客可以浏览各个 Tab；只有需要账号的路由
/// （添加/认领设备、个人资料）才跳转到登录页，并带上 `next` 供登录后返回。
/// 独立成纯函数，是为了能在单测里不依赖 widget 树直接验证；
/// [createAppRouter] 的 redirect 只是把当前状态转进来。
String? authRedirect({required bool loggedIn, required Uri uri}) {
  final path = uri.path;
  if (loggedIn && path == RoutePaths.login) return RoutePaths.home;
  if (!loggedIn && _requiresLogin(path)) {
    return Uri(
      path: RoutePaths.login,
      queryParameters: {'next': uri.toString()},
    ).toString();
  }
  return null;
}

GoRouter createAppRouter({
  bool loggedIn = false,
  AuthGateListenable? authListenable,
}) {
  // 启动先进入首页，不强制登录，也不强制绑定设备。
  const initialLocation = RoutePaths.home;
  // 用 CupertinoPage 而不是 MaterialPage：圆角转场之外，还带 iOS 的原生
  // 左缘滑动返回手势（MaterialPage 即使套 Cupertino 转场也没有手势）。
  Page<void> cupertinoPage(GoRouterState state, Widget child) =>
      CupertinoPage<void>(key: state.pageKey, child: child);
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: authListenable,
    redirect: (context, state) {
      if (authListenable == null) return null;
      return authRedirect(loggedIn: authListenable.isLoggedIn, uri: state.uri);
    },
    routes: [
      GoRoute(
        path: RoutePaths.login,
        pageBuilder: (context, state) => cupertinoPage(
          state,
          LoginScreen(next: state.uri.queryParameters['next']),
        ),
      ),
      GoRoute(
        path: RoutePaths.profile,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const ProfileScreen()),
      ),
      GoRoute(
        path: RoutePaths.addDevice,
        pageBuilder: (context, state) =>
            cupertinoPage(state, const AddDeviceScreen()),
        routes: [
          GoRoute(
            path: 'wifi',
            pageBuilder: (context, state) => cupertinoPage(
              state,
              WifiSetupScreen(
                deviceId: state.uri.queryParameters['device'] ?? '',
                thenClaim: state.uri.queryParameters['then'] == 'claim',
                preferredBleId: state.uri.queryParameters['ble'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: 'claim',
            pageBuilder: (context, state) => cupertinoPage(
              state,
              ClaimDeviceScreen(
                deviceId: state.uri.queryParameters['device'] ?? '',
              ),
            ),
          ),
        ],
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
  final loggedIn = ref.read(authGateProvider);
  final listenable = AuthGateListenable(isLoggedIn: loggedIn);
  final sub = ref.listen<bool>(authGateProvider, (previous, next) {
    listenable.update(next);
  });
  ref.onDispose(() {
    sub.close();
    listenable.dispose();
  });
  return createAppRouter(loggedIn: loggedIn, authListenable: listenable);
});
