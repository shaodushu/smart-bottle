import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bottle/models/time_range.dart';
import 'package:smart_bottle/models/voice.dart';
import 'package:smart_bottle/providers/debug_provider.dart';
import 'package:smart_bottle/providers/settings_provider.dart';
import 'package:smart_bottle/services/storage/local_store.dart';
import 'package:smart_bottle/theme/app_design_mode.dart';

import '../helpers/test_harness.dart';

void main() {
  test('settings validate, persist and roll back', () async {
    final harness = await createHarness();
    addTearDown(harness.container.dispose);
    final notifier = harness.container.read(settingsProvider.notifier);

    expect(harness.container.read(settingsProvider).drinkGoal, 8);

    expect(await notifier.setDrinkGoal(12), isNull);
    expect(harness.container.read(settingsProvider).drinkGoal, 12);
    expect(
      harness.prefs.getString(LocalStore.settingsKey),
      contains('"drinkGoal":12'),
    );

    expect(await notifier.setDrinkGoal(20), isNotNull);
    expect(harness.container.read(settingsProvider).drinkGoal, 12);

    expect(await notifier.setWaterThresholds(500, 300), isNotNull);
    expect(harness.container.read(settingsProvider).waterLow, 300);

    expect(await notifier.setDrinkGoal(10), isNull);
    harness.container.read(debugProvider.notifier).setFailSettingsWrite(true);
    expect(await notifier.setDrinkGoal(14), isNotNull);
    expect(harness.container.read(settingsProvider).drinkGoal, 10);
    harness.container.read(debugProvider.notifier).reset();

    expect(
      await notifier.setWindows(VoiceScene.drink, const [
        TimeRange(startMinute: 540, endMinute: 720),
        TimeRange(startMinute: 660, endMinute: 840),
      ]),
      isNull,
    );
    expect(harness.container.read(settingsProvider).drinkWindows, const [
      TimeRange(startMinute: 540, endMinute: 840),
    ]);

    expect(
      await notifier.setWindows(
        VoiceScene.drink,
        List.generate(
          6,
          (index) =>
              TimeRange(startMinute: index * 100, endMinute: index * 100 + 50),
        ),
      ),
      isNotNull,
    );

    expect(await notifier.setVolume(120), isNull);
    expect(harness.container.read(settingsProvider).volume, 100);

    expect(await notifier.setDesignMode(AppDesignMode.minimal), isNull);
    expect(
      harness.container.read(settingsProvider).designMode,
      AppDesignMode.minimal,
    );
  });
}
