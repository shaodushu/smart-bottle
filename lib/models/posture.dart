import 'package:flutter/foundation.dart';

enum PostureResult {
  upright,
  slouch;

  String get label => this == PostureResult.upright ? '坐姿良好' : '不够直';
}

@immutable
class PostureRecord {
  const PostureRecord({
    required this.time,
    required this.result,
    required this.score,
    required this.confidence,
    this.frameId,
  });

  final DateTime time;
  final PostureResult result;
  final int score;
  final double confidence;

  /// 这条记录对应的抓拍画面（后端 PostureRecord 主键）；没有截图时为 null。
  final int? frameId;

  bool get isReliable => confidence >= 0.6;

  bool get countsForUpright => isReliable && result == PostureResult.upright;

  String get timeLabel =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  PostureRecord copyWith({
    DateTime? time,
    PostureResult? result,
    int? score,
    double? confidence,
    int? frameId,
  }) {
    return PostureRecord(
      time: time ?? this.time,
      result: result ?? this.result,
      score: score ?? this.score,
      confidence: confidence ?? this.confidence,
      frameId: frameId ?? this.frameId,
    );
  }

  factory PostureRecord.fromApiJson(Map<String, dynamic> json) {
    final rawResult = json['result'] as String? ?? 'upright';
    return PostureRecord(
      time:
          DateTime.tryParse(json['time'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      result: rawResult == 'slouch'
          ? PostureResult.slouch
          : PostureResult.upright,
      score: (json['score'] as num?)?.toInt() ?? 0,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      frameId: (json['frame_id'] as num?)?.toInt(),
    );
  }
}

/// 识别到人时保存的一帧画面（App「最近画面」用）。
@immutable
class PostureFrame {
  const PostureFrame({
    required this.id,
    required this.time,
    required this.result,
    required this.score,
    required this.confidence,
  });

  final int id;
  final DateTime time;
  final PostureResult result;
  final int score;
  final double confidence;

  String get timeLabel =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  factory PostureFrame.fromApiJson(Map<String, dynamic> json) {
    return PostureFrame(
      id: (json['id'] as num?)?.toInt() ?? 0,
      time:
          DateTime.tryParse(json['time'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      result: (json['result'] as String? ?? 'upright') == 'slouch'
          ? PostureResult.slouch
          : PostureResult.upright,
      score: (json['score'] as num?)?.toInt() ?? 0,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
    );
  }
}

@immutable
class PostureDay {
  const PostureDay({required this.date, required this.records});

  final DateTime date;
  final List<PostureRecord> records;

  factory PostureDay.empty(DateTime date) =>
      PostureDay(date: date, records: const []);

  factory PostureDay.fromApiJson(Map<String, dynamic> json) {
    final rawRecords = json['records'] as List<dynamic>? ?? const [];
    return PostureDay(
      date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
      records: rawRecords
          .whereType<Map<String, dynamic>>()
          .map(PostureRecord.fromApiJson)
          .toList(),
    );
  }

  int get checks => records.length;

  int get uprightCount =>
      records.where((record) => record.countsForUpright).length;

  int get slouchCount =>
      records.where((record) => record.result == PostureResult.slouch).length;

  int get avgScore {
    if (records.isEmpty) return 0;
    final total = records.fold<int>(0, (sum, record) => sum + record.score);
    return (total / records.length).round();
  }

  List<PostureRecord> recent([int limit = 10]) {
    final list = [...records]..sort((a, b) => b.time.compareTo(a.time));
    return list.take(limit).toList();
  }

  PostureDay addRecord(PostureRecord record) {
    // 抽查复用「最近一轮识别」那条记录：同一时间戳的就替换，避免重复。
    final list = [
      ...records.where((item) => item.time != record.time),
      record,
    ]..sort((a, b) => b.time.compareTo(a.time));
    return PostureDay(date: date, records: list.take(10).toList());
  }

  PostureDay copyWith({DateTime? date, List<PostureRecord>? records}) {
    return PostureDay(
      date: date ?? this.date,
      records: records ?? this.records,
    );
  }
}
