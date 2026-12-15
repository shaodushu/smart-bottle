import '../../models/app_settings.dart';
import '../../models/app_snapshot.dart';
import '../../models/device.dart';
import '../../models/device_option.dart';
import '../../models/drink.dart';
import '../../models/posture.dart';
import '../../models/reminder.dart';
import 'dart:typed_data';

import '../../models/voice.dart';
import '../../models/water.dart';
import '../api/app_api_client.dart';
import 'smart_bottle_repository.dart';

/// 真实 API 实现：历史/操作/设置走 REST，实时数据由 MQTT 注入 provider。
class ApiSmartBottleRepository implements SmartBottleRepository {
  ApiSmartBottleRepository({AppApiClient? client, this.deviceId})
    : _client = client ?? AppApiClient();

  final AppApiClient _client;
  String? deviceId;

  String get _requireDevice {
    final id = deviceId;
    if (id == null || id.isEmpty) {
      throw const AppApiException('还没有绑定设备');
    }
    return id;
  }

  @override
  Future<AppSnapshot> loadSnapshot() {
    return _client.bootstrap(
      _requireDevice,
      settingsFallback: const AppSettings(),
      tzOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
    );
  }

  @override
  Future<List<DeviceOption>> listDevices() => _client.listDevices();

  @override
  Future<AppSettings> saveSettings(AppSettings settings) {
    return _client.saveSettings(_requireDevice, settings);
  }

  @override
  Future<Device> bindDevice(
    Device device, {
    String ssid = '',
    String? bindCode,
  }) async {
    final code = bindCode?.trim() ?? '';
    if (code.isEmpty) {
      throw const AppApiException('请输入设备绑定码');
    }
    final remote = await _client.bindDevice(device.id, code);
    deviceId = remote.id;
    return remote.copyWith(
      paired: true,
      ssid: ssid.isNotEmpty ? ssid : remote.ssid,
    );
  }

  @override
  Future<String> requestClaimCode(String deviceId) {
    return _client.requestClaimCode(deviceId);
  }

  @override
  Future<Device> claimAuto(String deviceId) async {
    final remote = await _client.claimAuto(deviceId);
    this.deviceId = remote.id;
    return remote.copyWith(paired: true);
  }

  @override
  Future<Device> unbindDevice() async {
    final id = deviceId;
    deviceId = null;
    if (id != null && id.isNotEmpty) {
      try {
        await _client.unbindDevice(id);
      } on AppApiException catch (error) {
        // 已不属于该账号（404）时本地照常解绑。
        if (error.statusCode != 404) rethrow;
      }
    }
    return Device.unpaired;
  }

  @override
  Future<List<DrinkDay>> loadDrinkDays({int count = 7}) {
    return _client.loadDrinkDays(_requireDevice, count: count);
  }

  @override
  Future<PostureRecord?> requestPostureCheck() {
    return _client.requestPostureCheck(_requireDevice);
  }

  @override
  Future<List<PostureFrame>> loadPostureFrames({int limit = 10}) {
    return _client.loadPostureFrames(_requireDevice, limit: limit);
  }

  @override
  Future<Uint8List?> postureFrameImage(int frameId) {
    return _client.fetchPostureFrameImage(_requireDevice, frameId);
  }

  @override
  Future<Uint8List?> postureLiveImage() {
    return _client.fetchPostureLive(_requireDevice);
  }

  @override
  Future<WaterReading> measureWater({int low = 300, int high = 500}) {
    return _client.measureWater(_requireDevice, low: low, high: high);
  }

  @override
  Future<int> tareWeight() => _client.tareWeight(_requireDevice);

  @override
  Future<int> calibrateWeight(double knownG) {
    return _client.calibrateWeight(_requireDevice, knownG: knownG);
  }

  @override
  Future<VoiceLibrary> loadVoices() => _client.loadVoices(_requireDevice);

  @override
  Future<VoiceClip> addVoice(VoiceDraft draft) {
    return _client.addVoice(_requireDevice, draft);
  }

  @override
  Future<VoiceClip> uploadRecordedVoice(VoiceDraft draft, Uint8List wav) {
    return _client.uploadVoice(
      _requireDevice,
      draft.scene,
      wav,
      name: draft.clipName,
      durationSeconds: draft.durationSeconds,
    );
  }

  @override
  Future<Uint8List?> voiceAudio(String clipId) =>
      _client.fetchVoiceAudio(_requireDevice, clipId);

  @override
  Future<VoiceClip> renameVoice(String clipId, String name) =>
      _client.renameVoice(_requireDevice, clipId, name);

  @override
  Future<void> selectVoice(VoiceScene scene, String id) async {
    await _client.selectVoice(_requireDevice, scene, id);
  }

  @override
  Future<void> resetVoice(VoiceScene scene) async {
    await _client.resetVoice(_requireDevice, scene);
  }

  @override
  Future<void> removeVoice(VoiceScene scene, String id) async {
    await _client.deleteVoice(_requireDevice, id);
  }

  @override
  Future<ReminderSummary> loadReminderSummary() {
    return _client.loadReminder(_requireDevice);
  }
}
