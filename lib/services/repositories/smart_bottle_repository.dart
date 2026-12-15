import 'dart:typed_data';

import '../../models/app_settings.dart';
import '../../models/app_snapshot.dart';
import '../../models/device.dart';
import '../../models/device_option.dart';
import '../../models/drink.dart';
import '../../models/posture.dart';
import '../../models/reminder.dart';
import '../../models/voice.dart';
import '../../models/water.dart';

/// App 只依赖这个接口，运行时由真实 API 实现提供数据。
abstract interface class SmartBottleRepository {
  Future<AppSnapshot> loadSnapshot();

  Future<List<DeviceOption>> listDevices();

  Future<AppSettings> saveSettings(AppSettings settings);

  Future<Device> bindDevice(
    Device device, {
    String ssid = '',
    String? bindCode,
  });

  /// 设备联网激活后申请邮件认领码。
  Future<String> requestClaimCode(String deviceId);

  /// 配网后自动绑定到当前账号（设备联网激活且未被绑定）。
  Future<Device> claimAuto(String deviceId);

  Future<Device> unbindDevice();

  Future<List<DrinkDay>> loadDrinkDays({int count = 7});

  Future<PostureRecord?> requestPostureCheck();

  /// 最近识别到人时的画面列表（最多 10 张）。
  Future<List<PostureFrame>> loadPostureFrames({int limit = 10});

  /// 某张抓拍画面的 JPEG 字节。
  Future<Uint8List?> postureFrameImage(int frameId);

  /// 实时画面（约 1 秒一帧；后端代拉设备摄像头）。
  Future<Uint8List?> postureLiveImage();

  Future<WaterReading> measureWater({int low = 300, int high = 500});

  /// 空杯归零：让设备把当前秤重记为 0，返回归零后的重量（g）。
  Future<int> tareWeight();

  /// 砝码校准：托盘上放已知克数的砝码，返回校准后的重量（g）。
  Future<int> calibrateWeight(double knownG);

  Future<VoiceLibrary> loadVoices();

  Future<VoiceClip> addVoice(VoiceDraft draft);

  /// 上传一段 WAV 录音并设为当前语音。
  Future<VoiceClip> uploadRecordedVoice(VoiceDraft draft, Uint8List wav);

  /// 取某条语音的 WAV（试听/下载）；没有音频返回 null。
  Future<Uint8List?> voiceAudio(String clipId);

  Future<void> selectVoice(VoiceScene scene, String id);

  Future<void> resetVoice(VoiceScene scene);

  Future<void> removeVoice(VoiceScene scene, String id);

  /// 给语音改显示名（录音/自定义语音）。
  Future<VoiceClip> renameVoice(String clipId, String name);

  Future<ReminderSummary> loadReminderSummary();
}
