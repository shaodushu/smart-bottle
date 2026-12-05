import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_bottle/app.dart';
import 'package:smart_bottle/models/app_settings.dart';
import 'package:smart_bottle/providers/dependency_providers.dart';
import 'package:smart_bottle/services/clock.dart';
import 'package:smart_bottle/services/provisioning/mock_provisioning_client.dart';
import 'package:smart_bottle/services/repositories/mock_smart_bottle_repository.dart';
import 'package:smart_bottle/services/storage/local_store.dart';
import 'package:smart_bottle/services/voice/voice_processor.dart';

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
  Duration provisioningDelay = Duration.zero,
}) async {
  final initial = settings ?? const AppSettings(onboardingCompleted: true);
  SharedPreferences.setMockInitialValues({
    LocalStore.settingsKey: jsonEncode(initial.toJson()),
  });
  final prefs = await SharedPreferences.getInstance();
  final clock = FixedClock(now ?? DateTime(2026, 12, 5, 15, 0));
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      clockProvider.overrideWithValue(clock),
      repositoryProvider.overrideWithValue(
        MockSmartBottleRepository(
          clock: clock,
          measureDelay: measureDelay,
          random: Random(7),
        ),
      ),
      provisioningClientProvider.overrideWithValue(
        MockProvisioningClient(delay: provisioningDelay),
      ),
      voiceProcessorProvider.overrideWithValue(
        const MockVoiceProcessor(
          previewDelay: Duration.zero,
          reviewDelay: Duration.zero,
        ),
      ),
    ],
  );
  return TestHarness(container: container, prefs: prefs);
}
