import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_bottle/app.dart';
import 'package:smart_bottle/models/app_settings.dart';
import 'package:smart_bottle/models/auth.dart';
import 'package:smart_bottle/providers/bootstrap_provider.dart';
import 'package:smart_bottle/providers/dependency_providers.dart';
import 'package:smart_bottle/providers/realtime_provider.dart';
import 'package:smart_bottle/providers/wifi_provisioning_provider.dart';
import 'package:smart_bottle/models/device.dart';
import 'package:smart_bottle/services/ble/wifi_provisioner.dart';
import 'package:smart_bottle/services/clock.dart';
import 'package:smart_bottle/services/storage/local_store.dart';

import 'fake_repository.dart';
import 'fake_seed.dart';

/// 测试中不连接 MQTT / 不启动兜底轮询定时器，避免挂起计时器导致 widget 测试失败。
class _NoopRealtimeService extends RealtimeService {
  _NoopRealtimeService(super.ref);

  @override
  void sync(Device device, BootstrapState bootstrap) {}
}

class TestHarness {
  TestHarness({required this.container, required this.prefs});

  final ProviderContainer container;
  final SharedPreferences prefs;

  Widget get app => UncontrolledProviderScope(
    container: container,
    child: const SmartBottleApp(),
  );
}

Future<TestHarness> createHarness({
  AppSettings? settings,
  DateTime? now,
  Duration measureDelay = Duration.zero,
  bool paired = true,
  bool loggedIn = true,
  Device? device,
  String? cameraHost,
  WifiProvisioner? wifiProvisioner,
  List<Override> extraOverrides = const [],
}) async {
  final initial = settings ?? AppSettings(onboardingCompleted: paired);
  final initialDevice = device ?? FakeSeed.device;
  final auth = AuthSession(
    token: 'test-token',
    expiresAt: DateTime(2099),
    user: FakeSeed.authUser,
  );
  SharedPreferences.setMockInitialValues({
    LocalStore.settingsKey: jsonEncode(initial.toJson()),
    if (paired) LocalStore.deviceKey: jsonEncode(initialDevice.toJson()),
    if (loggedIn) LocalStore.authKey: jsonEncode(auth.toJson()),
    LocalStore.cameraHostKey: ?cameraHost,
  });
  final prefs = await SharedPreferences.getInstance();
  final clock = FixedClock(now ?? DateTime(2026, 12, 5, 15, 0));
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      clockProvider.overrideWithValue(clock),
      repositoryProvider.overrideWithValue(
        FakeSmartBottleRepository(
          clock: clock,
          measureDelay: measureDelay,
          seedDevice: initialDevice,
          random: Random(7),
        ),
      ),
      realtimeProvider.overrideWith(_NoopRealtimeService.new),
      wifiConfigPersistProvider.overrideWithValue(
        ({required String ssid, required String password}) async {},
      ),
      if (wifiProvisioner != null)
        wifiProvisionerProvider.overrideWithValue(wifiProvisioner),
      ...extraOverrides,
    ],
  );
  return TestHarness(container: container, prefs: prefs);
}
