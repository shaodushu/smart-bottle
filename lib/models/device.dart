import 'package:flutter/foundation.dart';

@immutable
class Device {
  const Device({
    required this.id,
    required this.name,
    required this.online,
    required this.weightG,
    required this.lastHeartbeatLabel,
    required this.signal,
    required this.calibrationErrorG,
    required this.ssid,
    required this.paired,
    this.tdsActive = true,
    this.tdsLastPpm,
    this.tdsLastAt,
  });

  final String id;
  final String name;
  final bool online;
  final int weightG;
  final String lastHeartbeatLabel;
  final String signal;
  final double calibrationErrorG;
  final String ssid;
  final bool paired;

  /// TDS 探头是否在水中；false = 暂未开启检测（页面显示最近一次数据）。
  final bool tdsActive;
  final int? tdsLastPpm;
  final DateTime? tdsLastAt;

  /// 产品约定：满水容量 500 ml。秤已按空瓶去皮，weightG 即剩余水的克数。
  static const int defaultBottleCapacityMl = 500;

  int get bottleCapacityMl => defaultBottleCapacityMl;

  /// 剩余水量：1 g 水≈1 ml；超出容量按满水计。
  int get waterRemainingMl {
    if (weightG <= 0) return 0;
    if (weightG >= defaultBottleCapacityMl) {
      return defaultBottleCapacityMl;
    }
    return weightG;
  }

  static const unpaired = Device(
    id: '',
    name: '未绑定设备',
    online: false,
    weightG: 0,
    lastHeartbeatLabel: '—',
    signal: '—',
    calibrationErrorG: 0,
    ssid: '',
    paired: false,
    tdsActive: true,
  );

  Device copyWith({
    String? id,
    String? name,
    bool? online,
    int? weightG,
    String? lastHeartbeatLabel,
    String? signal,
    double? calibrationErrorG,
    String? ssid,
    bool? paired,
    bool? tdsActive,
    int? tdsLastPpm,
    DateTime? tdsLastAt,
  }) {
    return Device(
      id: id ?? this.id,
      name: name ?? this.name,
      online: online ?? this.online,
      weightG: weightG ?? this.weightG,
      lastHeartbeatLabel: lastHeartbeatLabel ?? this.lastHeartbeatLabel,
      signal: signal ?? this.signal,
      calibrationErrorG: calibrationErrorG ?? this.calibrationErrorG,
      ssid: ssid ?? this.ssid,
      paired: paired ?? this.paired,
      tdsActive: tdsActive ?? this.tdsActive,
      tdsLastPpm: tdsLastPpm ?? this.tdsLastPpm,
      tdsLastAt: tdsLastAt ?? this.tdsLastAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'online': online,
    'weightG': weightG,
    'lastHeartbeatLabel': lastHeartbeatLabel,
    'signal': signal,
    'calibrationErrorG': calibrationErrorG,
    'ssid': ssid,
    'paired': paired,
    'tdsActive': tdsActive,
    'tdsLastPpm': tdsLastPpm,
    'tdsLastAt': tdsLastAt?.toIso8601String(),
  };

  factory Device.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String? ?? '';
    return Device(
      id: id,
      name: json['name'] as String? ?? (id.isEmpty ? '未绑定设备' : id),
      online: json['online'] as bool? ?? false,
      weightG: (json['weightG'] as num?)?.toInt() ?? 0,
      lastHeartbeatLabel: json['lastHeartbeatLabel'] as String? ?? '—',
      signal: json['signal'] as String? ?? '—',
      calibrationErrorG: (json['calibrationErrorG'] as num?)?.toDouble() ?? 0,
      ssid: json['ssid'] as String? ?? '',
      paired: json['paired'] as bool? ?? id.isNotEmpty,
      tdsActive: json['tdsActive'] as bool? ?? true,
      tdsLastPpm: (json['tdsLastPpm'] as num?)?.toInt(),
      tdsLastAt: DateTime.tryParse(
        json['tdsLastAt'] as String? ?? '',
      )?.toLocal(),
    );
  }

  /// 服务端 app API 的 snake_case 设备字段。
  factory Device.fromApiJson(Map<String, dynamic> json) {
    final id = json['id'] as String? ?? '';
    return Device(
      id: id,
      name: json['name'] as String? ?? (id.isEmpty ? '未绑定设备' : id),
      online: json['online'] as bool? ?? false,
      weightG: (json['weight_g'] as num?)?.toInt() ?? 0,
      lastHeartbeatLabel: json['last_heartbeat_label'] as String? ?? '—',
      signal: json['signal'] as String? ?? '—',
      calibrationErrorG: (json['calibration_error_g'] as num?)?.toDouble() ?? 0,
      ssid: json['ssid'] as String? ?? '',
      paired: json['paired'] as bool? ?? id.isNotEmpty,
      tdsActive: json['tds_active'] as bool? ?? true,
      tdsLastPpm: (json['tds_last_ppm'] as num?)?.toInt(),
      tdsLastAt: DateTime.tryParse(
        json['tds_last_at'] as String? ?? '',
      )?.toLocal(),
    );
  }
}
