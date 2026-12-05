import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../config/app_config.dart';
import '../models/voice.dart';
import '../providers/settings_provider.dart';
import '../screens/debug/state_preview_screen.dart';
import '../screens/device/device_screen.dart';
import '../screens/drink/drink_screen.dart';
import '../screens/home/home_screen.dart';
import '../screens/onboarding/add_device_screen.dart';
import '../screens/posture/posture_screen.dart';
import '../screens/reminder/reminder_screen.dart';
import '../screens/settings/settings_screen.dart';
import '../screens/shell/app_shell.dart';
import '../screens/voice/voice_edit_screen.dart';
import '../screens/water/water_screen.dart';
import 'route_paths.dart';

GoRouter createAppRouter({required bool onboardingCompleted}) {
  final initialLocation = AppConfig.startRoute.isNotEmpty
      ? AppConfig.startRoute
      : (onboardingCompleted ? RoutePaths.home : RoutePaths.addDevice);
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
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

final routerProvider = Provider<GoRouter>((ref) {
  final onboardingCompleted =
      ref.read(settingsProvider).onboardingCompleted ||
      AppConfig.skipOnboarding;
  return createAppRouter(onboardingCompleted: onboardingCompleted);
});
