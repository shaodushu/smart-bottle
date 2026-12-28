import 'package:flutter/foundation.dart';

/// 硬件型号的可读名称（App 展示用）。
///
/// 型号值来自设备 `/status`、OTA 与管理端约定：
/// - `smart-bottle-s3`：旧款带摄像头一体板（V1）
/// - `bottle-v2`：新款无摄像头主控板
/// - `camera-v1`：独立摄像头板
String hardwareModelLabel(String model) {
  switch (model.trim()) {
    case 'smart-bottle-s3':
      return '智能水杯 v1';
    case 'bottle-v2':
      return '智能水杯 v2';
    case 'camera-v1':
      return '独立摄像头';
    default:
      return model.trim();
  }
}

/// 固件版本展示：`1.0.6` → `v1.0.6`；空版本返回空串。
String firmwareVersionLabel(String version) {
  final trimmed = version.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('v') || trimmed.startsWith('V')) return trimmed;
  return 'v$trimmed';
}

/// 主设备关联的独立摄像头（`AppDeviceOut.camera`，未关联时为 null）。
///
/// 字段对应服务端：`{id, name, model, online, fw_version, ip_address,
/// last_seen_at}`。App 本地缓存使用 camelCase 的 [toJson]/[fromJson]。
@immutable
class DeviceCamera {
  const DeviceCamera({
    required this.id,
    this.name = '',
    this.model = '',
    this.online = false,
    this.fwVersion = '',
    this.ipAddress = '',
    this.lastSeenAt,
  });

  final String id;
  final String name;
  final String model;
  final bool online;
  final String fwVersion;
  final String ipAddress;
  final DateTime? lastSeenAt;

  String get modelLabel => hardwareModelLabel(model);
  String get firmwareLabel => firmwareVersionLabel(fwVersion);
  bool get hasId => id.trim().isNotEmpty;

  DeviceCamera copyWith({
    String? id,
    String? name,
    String? model,
    bool? online,
    String? fwVersion,
    String? ipAddress,
    DateTime? lastSeenAt,
  }) {
    return DeviceCamera(
      id: id ?? this.id,
      name: name ?? this.name,
      model: model ?? this.model,
      online: online ?? this.online,
      fwVersion: fwVersion ?? this.fwVersion,
      ipAddress: ipAddress ?? this.ipAddress,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    );
  }

  /// 服务端 app API 的 snake_case 摄像头字段。
  factory DeviceCamera.fromApiJson(Map<String, dynamic> json) {
    return DeviceCamera(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      model: json['model'] as String? ?? '',
      online: json['online'] as bool? ?? false,
      fwVersion: json['fw_version'] as String? ?? '',
      ipAddress: json['ip_address'] as String? ?? '',
      lastSeenAt: DateTime.tryParse(
        json['last_seen_at'] as String? ?? '',
      )?.toLocal(),
    );
  }

  /// App 本地缓存格式（camelCase，与 [Device.toJson] 保持一致）。
  factory DeviceCamera.fromJson(Map<String, dynamic> json) {
    return DeviceCamera(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      model: json['model'] as String? ?? '',
      online: json['online'] as bool? ?? false,
      fwVersion: json['fwVersion'] as String? ?? '',
      ipAddress: json['ipAddress'] as String? ?? '',
      lastSeenAt: DateTime.tryParse(
        json['lastSeenAt'] as String? ?? '',
      )?.toLocal(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'model': model,
    'online': online,
    'fwVersion': fwVersion,
    'ipAddress': ipAddress,
    'lastSeenAt': lastSeenAt?.toIso8601String(),
  };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is DeviceCamera &&
            other.id == id &&
            other.name == name &&
            other.model == model &&
            other.online == online &&
            other.fwVersion == fwVersion &&
            other.ipAddress == ipAddress &&
            other.lastSeenAt == lastSeenAt;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    model,
    online,
    fwVersion,
    ipAddress,
    lastSeenAt,
  );
}

/// [Device.copyWith] 的哨兵：区分“未传 camera（保留）”与“显式传 null（清空）”。
const Object _keepCamera = Object();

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
    this.model = '',
    this.fwVersion = '',
    this.camera,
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

  /// 硬件型号（`smart-bottle-s3` / `bottle-v2` / `camera-v1` 等）。
  final String model;

  /// 主设备固件版本（App 之前未解析，独立摄像头方案开始展示）。
  final String fwVersion;

  /// 主设备关联的独立摄像头；未关联（或后端尚未下发）时为 null。
  final DeviceCamera? camera;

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

  String get modelLabel => hardwareModelLabel(model);
  String get firmwareLabel => firmwareVersionLabel(fwVersion);

  /// 已关联独立摄像头（有非空摄像头设备 ID）。
  bool get hasSeparateCamera => camera != null && camera!.hasId;

  /// 局域网/直连摄像头应匹配的设备 ID：关联了独立摄像头用摄像头 ID，
  /// 否则沿用旧逻辑用主设备 ID（旧一体板）。
  String get cameraMatchDeviceId =>
      hasSeparateCamera ? camera!.id.trim() : id;

  /// 设备页展示的型号/固件行；旧缓存缺字段时为空串。
  String get specLabel {
    final parts = <String>[
      if (modelLabel.isNotEmpty) '型号 $modelLabel',
      if (firmwareLabel.isNotEmpty) '固件 $firmwareLabel',
    ];
    return parts.join(' · ');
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
    String? model,
    String? fwVersion,
    Object? camera = _keepCamera,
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
      model: model ?? this.model,
      fwVersion: fwVersion ?? this.fwVersion,
      camera: identical(camera, _keepCamera)
          ? this.camera
          : camera as DeviceCamera?,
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
    'model': model,
    'fwVersion': fwVersion,
    'camera': camera?.toJson(),
  };

  /// 旧缓存没有 model/fwVersion/camera 时按默认值兼容读取。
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
      model: json['model'] as String? ?? '',
      fwVersion: json['fwVersion'] as String? ?? '',
      camera: _cameraFrom(json['camera'], api: false),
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
      model: json['model'] as String? ?? '',
      fwVersion: json['fw_version'] as String? ?? '',
      camera: _cameraFrom(json['camera'], api: true),
    );
  }

  static DeviceCamera? _cameraFrom(Object? raw, {required bool api}) {
    if (raw is! Map) return null;
    final map = <String, dynamic>{
      for (final entry in raw.entries) entry.key.toString(): entry.value,
    };
    return api ? DeviceCamera.fromApiJson(map) : DeviceCamera.fromJson(map);
  }
}
