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
  });

  final AppSettings settings;
  final UserProfile user;
  final Device device;
  final List<DrinkDay> drinkDays;
  final PostureDay postureToday;
  final List<WaterReading> waterReadings;
  final VoiceLibrary voices;
  final ReminderSummary reminder;
}
