import 'package:flutter/foundation.dart';

enum WaterGrade {
  good,
  medium,
  bad;

  String get label {
    switch (this) {
      case WaterGrade.good:
        return '优';
      case WaterGrade.medium:
        return '一般';
      case WaterGrade.bad:
        return '偏高';
    }
  }

  static WaterGrade fromPpm(int ppm, {int low = 300, int high = 500}) {
    if (ppm < low) return WaterGrade.good;
    if (ppm <= high) return WaterGrade.medium;
    return WaterGrade.bad;
  }
}

@immutable
class WaterReading {
  const WaterReading({
    required this.time,
    required this.ppm,
    required this.grade,
  });

  final DateTime time;
  final int ppm;
  final WaterGrade grade;

  String get timeLabel =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  String get dateLabel =>
      '${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')} $timeLabel';

  WaterReading copyWith({DateTime? time, int? ppm, WaterGrade? grade}) {
    return WaterReading(
      time: time ?? this.time,
      ppm: ppm ?? this.ppm,
      grade: grade ?? this.grade,
    );
  }

  factory WaterReading.fromApiJson(Map<String, dynamic> json) {
    final ppm = (json['ppm'] as num?)?.toInt() ?? 0;
    final rawGrade = json['grade'] as String?;
    return WaterReading(
      time:
          DateTime.tryParse(json['time'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      ppm: ppm,
      grade: WaterGrade.values.firstWhere(
        (value) => value.name == rawGrade,
        orElse: () => WaterGrade.fromPpm(ppm),
      ),
    );
  }
}
