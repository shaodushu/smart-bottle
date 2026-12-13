import 'package:flutter/foundation.dart';

enum DrinkEventType {
  drank,
  missed,
  refill,
  away;

  String get label {
    switch (this) {
      case DrinkEventType.drank:
        return '喝了';
      case DrinkEventType.missed:
        return '没喝到';
      case DrinkEventType.refill:
        return '加了水';
      case DrinkEventType.away:
        return '离开';
    }
  }

  bool get counts => this == DrinkEventType.drank;
}

@immutable
class DrinkEvent {
  const DrinkEvent({
    required this.time,
    required this.type,
    this.amountMl = 0,
    this.awayMinutes = 0,
  });

  final DateTime time;
  final DrinkEventType type;
  final int amountMl;
  final int awayMinutes;

  String get timeLabel =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  String get chipLabel {
    switch (type) {
      case DrinkEventType.drank:
        return '计次';
      case DrinkEventType.missed:
        return '不计';
      case DrinkEventType.refill:
        return '不计';
      case DrinkEventType.away:
        return '离开 $awayMinutes 分';
    }
  }

  String get bodyLabel {
    switch (type) {
      case DrinkEventType.drank:
        return '喝了 $amountMl ml';
      case DrinkEventType.missed:
        return '拿起又放回，没喝到';
      case DrinkEventType.refill:
        return '加了水';
      case DrinkEventType.away:
        return '离开太久，不算';
    }
  }

  DrinkEvent copyWith({
    DateTime? time,
    DrinkEventType? type,
    int? amountMl,
    int? awayMinutes,
  }) {
    return DrinkEvent(
      time: time ?? this.time,
      type: type ?? this.type,
      amountMl: amountMl ?? this.amountMl,
      awayMinutes: awayMinutes ?? this.awayMinutes,
    );
  }

  factory DrinkEvent.fromApiJson(Map<String, dynamic> json) {
    final rawType = json['type'] as String? ?? 'drank';
    return DrinkEvent(
      time:
          DateTime.tryParse(json['time'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      type: DrinkEventType.values.firstWhere(
        (value) => value.name == rawType,
        orElse: () => DrinkEventType.drank,
      ),
      amountMl: (json['amount_ml'] as num?)?.toInt() ?? 0,
      awayMinutes: (json['away_minutes'] as num?)?.toInt() ?? 0,
    );
  }
}

@immutable
class DrinkDay {
  const DrinkDay({
    required this.date,
    required this.goalAtDay,
    required this.events,
  });

  final DateTime date;
  final int goalAtDay;
  final List<DrinkEvent> events;

  factory DrinkDay.empty(DateTime date, {int goal = 8}) {
    return DrinkDay(date: date, goalAtDay: goal, events: const []);
  }

  factory DrinkDay.fromApiJson(Map<String, dynamic> json) {
    final rawEvents = json['events'] as List<dynamic>? ?? const [];
    return DrinkDay(
      date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
      goalAtDay: (json['goal_at_day'] as num?)?.toInt() ?? 8,
      events: rawEvents
          .whereType<Map<String, dynamic>>()
          .map(DrinkEvent.fromApiJson)
          .toList(),
    );
  }

  int get drankCount => events.where((event) => event.type.counts).length;

  int get totalMl => events
      .where((event) => event.type.counts)
      .fold(0, (total, event) => total + event.amountMl);

  bool get isEmpty => events.isEmpty;

  DrinkEvent? get lastDrankEvent {
    for (final event in sortedEvents) {
      if (event.type.counts) return event;
    }
    return null;
  }

  List<DrinkEvent> get sortedEvents {
    final list = [...events]..sort((a, b) => b.time.compareTo(a.time));
    return list;
  }

  DrinkDay copyWith({
    DateTime? date,
    int? goalAtDay,
    List<DrinkEvent>? events,
  }) {
    return DrinkDay(
      date: date ?? this.date,
      goalAtDay: goalAtDay ?? this.goalAtDay,
      events: events ?? this.events,
    );
  }

  DrinkDay addEvent(DrinkEvent event) {
    return copyWith(events: [...events, event]);
  }
}
