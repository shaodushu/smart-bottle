import 'package:flutter/foundation.dart';

/// 设备选择列表用的轻量 DTO，不强行复用 App 内单设备 [Device]。
@immutable
class DeviceOption {
  const DeviceOption({
    required this.id,
    required this.name,
    required this.model,
    required this.online,
    this.lastSeenLabel = '',
    this.weightG,
    this.tdsPpm,
    this.batteryPct,
  });

  final String id;
  final String name;
  final String model;
  final bool online;
  final String lastSeenLabel;
  final int? weightG;
  final int? tdsPpm;
  final int? batteryPct;

  String get modelLabel {
    switch (model) {
      case 'desk-dock-s3':
        return '桌面基座';
      case 'bottle-base-c3':
        return '检测底座';
      case 'smart-bottle-s3':
        return '喝一杯水';
      default:
        return model.isEmpty ? '未知型号' : model;
    }
  }

  factory DeviceOption.fromApiJson(Map<String, dynamic> json) {
    return DeviceOption(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      model: json['model'] as String? ?? '',
      online: json['online'] as bool? ?? false,
      lastSeenLabel:
          json['last_seen_label'] as String? ??
          (json['last_seen_at'] == null ? '还没上线' : ''),
      weightG: (json['weight_g'] as num?)?.toInt(),
      tdsPpm: (json['tds_ppm'] as num?)?.toInt(),
      batteryPct: (json['battery_pct'] as num?)?.toInt(),
    );
  }
}
