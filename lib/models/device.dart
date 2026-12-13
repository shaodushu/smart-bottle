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

  static const demo = Device(
    id: 'demo-01',
    name: '托盘 demo-01',
    online: true,
    weightG: 412,
    lastHeartbeatLabel: '3 秒前',
    signal: '强',
    calibrationErrorG: 1.2,
    ssid: 'WangHome',
    paired: true,
  );

  /// 解绑/退出登录后的空状态。不要复用 [demo]，否则设备页会显示
  /// 「托盘 demo-01 / 412 g / WangHome」这些演示值，看起来像设备还在。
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
  };

  factory Device.fromJson(Map<String, dynamic> json) {
    return Device(
      id: json['id'] as String? ?? demo.id,
      name: json['name'] as String? ?? demo.name,
      online: json['online'] as bool? ?? demo.online,
      weightG: (json['weightG'] as num?)?.toInt() ?? demo.weightG,
      lastHeartbeatLabel:
          json['lastHeartbeatLabel'] as String? ?? demo.lastHeartbeatLabel,
      signal: json['signal'] as String? ?? demo.signal,
      calibrationErrorG:
          (json['calibrationErrorG'] as num?)?.toDouble() ??
          demo.calibrationErrorG,
      ssid: json['ssid'] as String? ?? demo.ssid,
      paired: json['paired'] as bool? ?? demo.paired,
    );
  }

  /// 服务端 app API 的 snake_case 设备字段。
  factory Device.fromApiJson(Map<String, dynamic> json) {
    final id = json['id'] as String? ?? demo.id;
    return Device(
      id: id,
      name: json['name'] as String? ?? id,
      online: json['online'] as bool? ?? false,
      weightG: (json['weight_g'] as num?)?.toInt() ?? 0,
      lastHeartbeatLabel: json['last_heartbeat_label'] as String? ?? '还没心跳',
      signal: json['signal'] as String? ?? '—',
      calibrationErrorG: (json['calibration_error_g'] as num?)?.toDouble() ?? 0,
      ssid: json['ssid'] as String? ?? '',
      paired: json['paired'] as bool? ?? true,
    );
  }
}
