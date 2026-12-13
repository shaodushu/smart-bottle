import 'package:flutter/foundation.dart';

import 'device.dart';
import 'drink.dart';
import 'posture.dart';
import 'reminder.dart';
import 'water.dart';

/// 后端发布的 `smartbottle/v1/app/{device_id}/state` 保留消息。
@immutable
class RemoteState {
  const RemoteState({
    required this.ts,
    required this.todayDate,
    required this.device,
    required this.drinkEvents,
    required this.postureRecords,
    required this.waterReadings,
    required this.reminder,
  });

  final DateTime ts;
  final String todayDate;
  final Device device;
  final List<DrinkEvent> drinkEvents;
  final List<PostureRecord> postureRecords;
  final List<WaterReading> waterReadings;
  final ReminderSummary reminder;

  factory RemoteState.fromJson(Map<String, dynamic> json) {
    final rawDrink = json['drink_events'] as List<dynamic>? ?? const [];
    final rawPosture = json['posture_records'] as List<dynamic>? ?? const [];
    final rawWater = json['water_readings'] as List<dynamic>? ?? const [];
    return RemoteState(
      ts:
          DateTime.tryParse(json['ts'] as String? ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      todayDate: json['today_date'] as String? ?? '',
      device: Device.fromApiJson(
        json['device'] as Map<String, dynamic>? ?? const {},
      ),
      drinkEvents: rawDrink
          .whereType<Map<String, dynamic>>()
          .map(DrinkEvent.fromApiJson)
          .toList(),
      postureRecords: rawPosture
          .whereType<Map<String, dynamic>>()
          .map(PostureRecord.fromApiJson)
          .toList(),
      waterReadings: rawWater
          .whereType<Map<String, dynamic>>()
          .map(WaterReading.fromApiJson)
          .toList(),
      reminder: ReminderSummary.fromApiJson(
        json['reminder'] as Map<String, dynamic>? ?? const {},
      ),
    );
  }
}
