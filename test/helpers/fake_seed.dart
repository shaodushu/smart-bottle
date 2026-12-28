import 'package:smart_bottle/models/app_settings.dart';
import 'package:smart_bottle/models/auth.dart';
import 'package:smart_bottle/models/app_snapshot.dart';
import 'package:smart_bottle/models/device.dart';
import 'package:smart_bottle/models/drink.dart';
import 'package:smart_bottle/models/posture.dart';
import 'package:smart_bottle/models/reminder.dart';
import 'package:smart_bottle/models/user_profile.dart';
import 'package:smart_bottle/models/voice.dart';
import 'package:smart_bottle/models/water.dart';
import 'package:smart_bottle/services/clock.dart';
import 'package:smart_bottle/utils/date_formats.dart';

/// 测试夹具：只在 `test/` 下使用，产品运行时不包含任何演示数据。
class FakeSeed {
  const FakeSeed._();

  static const device = Device(
    id: 'test-01',
    name: '托盘 test-01',
    online: true,
    weightG: 412,
    lastHeartbeatLabel: '3 秒前',
    signal: '强',
    calibrationErrorG: 1.2,
    ssid: 'TestWiFi',
    paired: true,
    model: 'smart-bottle-s3',
    fwVersion: '1.0.9',
  );

  /// 新款无摄像头主控 + 已关联的独立摄像头（分离式方案）。
  static const cameraDevice = Device(
    id: 'test-01',
    name: '托盘 test-01',
    online: true,
    weightG: 412,
    lastHeartbeatLabel: '3 秒前',
    signal: '强',
    calibrationErrorG: 1.2,
    ssid: 'TestWiFi',
    paired: true,
    model: 'bottle-v2',
    fwVersion: '2.0.1',
    camera: DeviceCamera(
      id: 'cam-01',
      name: 'SB-CAM-01',
      model: 'camera-v1',
      online: true,
      fwVersion: '0.1.0',
      ipAddress: '192.168.3.50',
    ),
  );

  static const user = UserProfile(name: '测试用户');

  static const authUser = AuthUser(
    id: 'test-user',
    email: 'test@example.com',
    displayName: '测试用户',
    avatar: '🐳',
  );

  static const voices = VoiceLibrary(
    clips: {
      VoiceScene.drink: [
        VoiceClip(
          id: 'drink_builtin_1',
          name: '喝水提醒',
          source: VoiceSource.builtin,
          durationSeconds: 8.2,
        ),
        VoiceClip(
          id: 'drink_builtin_2',
          name: '温水提醒',
          source: VoiceSource.builtin,
          durationSeconds: 7.1,
        ),
      ],
      VoiceScene.posture: [
        VoiceClip(
          id: 'posture_builtin_1',
          name: '坐直啦',
          source: VoiceSource.builtin,
          durationSeconds: 6.8,
        ),
      ],
    },
    currentIds: {
      VoiceScene.drink: 'drink_builtin_1',
      VoiceScene.posture: 'posture_builtin_1',
    },
  );

  static AppSnapshot snapshot({
    AppSettings settings = const AppSettings(),
    Clock clock = const SystemClock(),
    Device? device,
  }) {
    final now = clock.now();
    return AppSnapshot(
      settings: settings,
      user: user,
      device: device ?? FakeSeed.device,
      drinkDays: drinkDays(now),
      postureToday: postureToday(now),
      waterReadings: waterReadings(now),
      voices: voices,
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
      if (index == 5) return DrinkDay.empty(date, goal: 8);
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
