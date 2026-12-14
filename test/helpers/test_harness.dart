import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_bottle/app.dart';
import 'package:smart_bottle/models/app_settings.dart';
import 'package:smart_bottle/models/auth.dart';
import 'package:smart_bottle/providers/dependency_providers.dart';
import 'package:smart_bottle/services/clock.dart';
import 'package:smart_bottle/services/storage/local_store.dart';

import 'fake_repository.dart';
import 'fake_seed.dart';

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
  List<Override> extraOverrides = const [],
}) async {
  final initial = settings ?? AppSettings(onboardingCompleted: paired);
  final auth = AuthSession(
    token: 'test-token',
    expiresAt: DateTime(2099),
    user: FakeSeed.authUser,
  );
  SharedPreferences.setMockInitialValues({
    LocalStore.settingsKey: jsonEncode(initial.toJson()),
    if (paired) LocalStore.deviceKey: jsonEncode(FakeSeed.device.toJson()),
    if (loggedIn) LocalStore.authKey: jsonEncode(auth.toJson()),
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
          random: Random(7),
        ),
      ),
      ...extraOverrides,
    ],
  );
  return TestHarness(container: container, prefs: prefs);
}
