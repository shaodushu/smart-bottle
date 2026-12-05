import '../../models/app_settings.dart';
import '../../models/app_snapshot.dart';
import '../../models/device.dart';
import '../../models/drink.dart';
import '../../models/posture.dart';
import '../../models/reminder.dart';
import '../../models/user_profile.dart';
import '../../models/voice.dart';
import '../../models/water.dart';
import '../clock.dart';
import '../../utils/date_formats.dart';

class MockSeed {
  const MockSeed._();

  static AppSnapshot snapshot({
    AppSettings settings = const AppSettings(),
    Clock clock = const SystemClock(),
  }) {
    final now = clock.now();
    return AppSnapshot(
      settings: settings,
      user: UserProfile.demo,
      device: Device.demo,
      drinkDays: drinkDays(now),
      postureToday: postureToday(now),
      waterReadings: waterReadings(now),
      voices: VoiceLibrary.defaults(),
      reminder: reminderSummary(now),
    );
  }

  static List<DrinkDay> drinkDays(DateTime now) {
    final today = dateOnly(now);
    return List.generate(7, (index) {
      final date = today.subtract(Duration(days: 6 - index));
      if (index == 6) {
        return DrinkDay(
          date: date,
          goalAtDay: 8,
          events: _todayDrinkEvents(now),
        );
      }
      if (index == 5) {
        // 昨天为空：喝水页左箭头一次即可看到 S7 空态。
        return DrinkDay.empty(date, goal: 8);
      }
      final count = [2, 3, 2, 4, 3][index % 5];
      return DrinkDay(
        date: date,
        goalAtDay: 8,
        events: List.generate(count, (eventIndex) {
          final hour = 9 + eventIndex * 2;
          return DrinkEvent(
            time: DateTime(date.year, date.month, date.day, hour, 15),
            type: DrinkEventType.drank,
            amountMl: 90 + eventIndex * 20,
          );
        }),
      );
    });
  }

  static List<DrinkEvent> _todayDrinkEvents(DateTime now) {
    DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));
    return [
      DrinkEvent(time: ago(20), type: DrinkEventType.drank, amountMl: 120),
      DrinkEvent(time: ago(60), type: DrinkEventType.drank, amountMl: 90),
      DrinkEvent(time: ago(120), type: DrinkEventType.missed),
      DrinkEvent(time: ago(180), type: DrinkEventType.refill),
      DrinkEvent(time: ago(240), type: DrinkEventType.drank, amountMl: 120),
      DrinkEvent(time: ago(300), type: DrinkEventType.away, awayMinutes: 34),
      DrinkEvent(time: ago(360), type: DrinkEventType.drank, amountMl: 140),
    ];
  }

  static PostureDay postureToday(DateTime now) {
    final scores = [92, 58, 88, 85, 54, 90, 86];
    final results = [
      PostureResult.upright,
      PostureResult.slouch,
      PostureResult.upright,
      PostureResult.upright,
      PostureResult.slouch,
      PostureResult.upright,
      PostureResult.upright,
    ];
    final records = List.generate(7, (index) {
      return PostureRecord(
        time: now.subtract(Duration(minutes: 30 * (index + 1))),
        result: results[index],
        score: scores[index],
        confidence: 0.9,
      );
    });
    return PostureDay(date: dateOnly(now), records: records);
  }

  static List<WaterReading> waterReadings(DateTime now) {
    return [
      WaterReading(
        time: now.subtract(const Duration(hours: 2)),
        ppm: 138,
        grade: WaterGrade.good,
      ),
      WaterReading(
        time: now.subtract(const Duration(days: 1)),
        ppm: 412,
        grade: WaterGrade.medium,
      ),
      WaterReading(
        time: now.subtract(const Duration(days: 2)),
        ppm: 260,
        grade: WaterGrade.good,
      ),
      WaterReading(
        time: now.subtract(const Duration(days: 3)),
        ppm: 305,
        grade: WaterGrade.medium,
      ),
    ];
  }

  static ReminderSummary reminderSummary(DateTime now) {
    return const ReminderSummary(
      todayCount: 2,
      lastAtLabel: '14:02',
      lastSceneLabel: '喝水',
      nextAtLabel: '15:00',
    );
  }
}
