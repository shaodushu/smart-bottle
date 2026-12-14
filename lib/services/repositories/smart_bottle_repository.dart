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

  Future<Device> unbindDevice();

  Future<List<DrinkDay>> loadDrinkDays({int count = 7});

  Future<PostureRecord?> requestPostureCheck();

  Future<WaterReading> measureWater({int low = 300, int high = 500});

  Future<VoiceLibrary> loadVoices();

  Future<VoiceClip> addVoice(VoiceDraft draft);

  Future<void> selectVoice(VoiceScene scene, String id);

  Future<void> resetVoice(VoiceScene scene);

  Future<void> removeVoice(VoiceScene scene, String id);

  Future<ReminderSummary> loadReminderSummary();
}
