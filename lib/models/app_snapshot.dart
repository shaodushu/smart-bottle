import 'app_settings.dart';
import 'device.dart';
import 'drink.dart';
import 'posture.dart';
import 'reminder.dart';
import 'user_profile.dart';
import 'voice.dart';
import 'water.dart';

class AppSnapshot {
  const AppSnapshot({
    required this.settings,
    required this.user,
    required this.device,
    required this.drinkDays,
    required this.postureToday,
    required this.waterReadings,
    required this.voices,
    required this.reminder,
    this.serverTime,
  });

  final AppSettings settings;
  final UserProfile user;
  final Device device;
  final List<DrinkDay> drinkDays;
  final PostureDay postureToday;
  final List<WaterReading> waterReadings;
  final VoiceLibrary voices;
  final ReminderSummary reminder;
  final DateTime? serverTime;

  factory AppSnapshot.fromBootstrapJson(
    Map<String, dynamic> json, {
    required AppSettings settingsFallback,
  }) {
    final rawUser = json['user'] as Map<String, dynamic>? ?? const {};
    final rawDevice = json['device'] as Map<String, dynamic>? ?? const {};
    final rawDays = json['drink_days'] as List<dynamic>? ?? const [];
    final rawPosture = json['posture_today'] as Map<String, dynamic>?;
    final rawWater = json['water_readings'] as List<dynamic>? ?? const [];
    final rawVoices = json['voices'] as Map<String, dynamic>? ?? const {};
    final rawReminder = json['reminder'] as Map<String, dynamic>? ?? const {};
    final settings = AppSettings.fromApiJson(
      json['settings'] as Map<String, dynamic>? ?? const {},
      fallback: settingsFallback,
    );
    return AppSnapshot(
      settings: settings,
      user: UserProfile(
        name: rawUser['name'] as String? ?? '',
      ),
      device: Device.fromApiJson(rawDevice),
      drinkDays: rawDays
          .whereType<Map<String, dynamic>>()
          .map(DrinkDay.fromApiJson)
          .toList(),
      postureToday: rawPosture == null
          ? PostureDay.empty(DateTime.now())
          : PostureDay.fromApiJson(rawPosture),
      waterReadings: rawWater
          .whereType<Map<String, dynamic>>()
          .map(WaterReading.fromApiJson)
          .toList(),
      voices: VoiceLibrary.fromApiJson(rawVoices),
      reminder: ReminderSummary.fromApiJson(rawReminder),
      serverTime: DateTime.tryParse(
        json['server_time'] as String? ?? '',
      )?.toUtc(),
    );
  }
}
