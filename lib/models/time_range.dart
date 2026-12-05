import 'package:flutter/material.dart';

/// 分钟制时段，范围 [startMinute, endMinute)。
///
/// 本期不支持跨零点：必须满足 0 ≤ start < end ≤ 1440。
@immutable
class TimeRange {
  const TimeRange({required this.startMinute, required this.endMinute});

  final int startMinute;
  final int endMinute;

  factory TimeRange.fromTimes(TimeOfDay start, TimeOfDay end) {
    return TimeRange(
      startMinute: start.hour * 60 + start.minute,
      endMinute: end.hour * 60 + end.minute,
    );
  }

  factory TimeRange.fromJson(Map<String, dynamic> json) {
    return TimeRange(
      startMinute: (json['start'] as num?)?.toInt() ?? 0,
      endMinute: (json['end'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {'start': startMinute, 'end': endMinute};

  bool get isValid =>
      startMinute >= 0 && endMinute <= 1440 && startMinute < endMinute;

  bool contains(int minute) => minute >= startMinute && minute < endMinute;

  bool overlaps(TimeRange other) =>
      startMinute < other.endMinute && other.startMinute < endMinute;

  TimeRange merge(TimeRange other) {
    return TimeRange(
      startMinute: startMinute < other.startMinute
          ? startMinute
          : other.startMinute,
      endMinute: endMinute > other.endMinute ? endMinute : other.endMinute,
    );
  }

  TimeOfDay get startTime =>
      TimeOfDay(hour: startMinute ~/ 60, minute: startMinute % 60);

  TimeOfDay get endTime => TimeOfDay(
    hour: endMinute ~/ 60 == 24 ? 0 : endMinute ~/ 60,
    minute: endMinute % 60,
  );

  String get label => '${_format(startMinute)}–${_format(endMinute)}';

  static String _format(int minute) {
    if (minute >= 1440) return '24:00';
    final hour = (minute ~/ 60).toString().padLeft(2, '0');
    final min = (minute % 60).toString().padLeft(2, '0');
    return '$hour:$min';
  }

  @override
  bool operator ==(Object other) =>
      other is TimeRange &&
      other.startMinute == startMinute &&
      other.endMinute == endMinute;

  @override
  int get hashCode => Object.hash(startMinute, endMinute);
}

/// 合并重叠或相接的时段，并按开始时间排序。
List<TimeRange> mergeTimeRanges(Iterable<TimeRange> ranges) {
  final sorted = ranges.where((range) => range.isValid).toList()
    ..sort((a, b) => a.startMinute.compareTo(b.startMinute));
  final merged = <TimeRange>[];
  for (final range in sorted) {
    if (merged.isEmpty) {
      merged.add(range);
      continue;
    }
    final last = merged.last;
    if (range.startMinute <= last.endMinute) {
      merged[merged.length - 1] = last.merge(range);
    } else {
      merged.add(range);
    }
  }
  return merged;
}
