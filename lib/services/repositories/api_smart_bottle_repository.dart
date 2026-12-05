import '../../models/app_settings.dart';
import '../../models/app_snapshot.dart';
import '../../models/device.dart';
import '../../models/drink.dart';
import '../../models/posture.dart';
import '../../models/reminder.dart';
import '../../models/voice.dart';
import '../../models/water.dart';
import 'smart_bottle_repository.dart';

/// 真实 API 骨架。
///
/// 服务器端口与接口契约（endpoint/字段/鉴权）尚未确定，先保留接口；
/// 当前默认注入 MockSmartBottleRepository，UI 不直接依赖本类。
class ApiSmartBottleRepository implements SmartBottleRepository {
  const ApiSmartBottleRepository();

  Never _todo(String method) {
    throw UnimplementedError('真实 API 尚未接入：$method（等待端口与接口契约）');
  }

  @override
  Future<AppSnapshot> loadSnapshot() => _todo('loadSnapshot');

  @override
  Future<AppSettings> saveSettings(AppSettings settings) =>
      _todo('saveSettings');

  @override
  Future<Device> bindDevice(Device device, {required String ssid}) =>
      _todo('bindDevice');

  @override
  Future<Device> unbindDevice() => _todo('unbindDevice');

  @override
  Future<List<DrinkDay>> loadDrinkDays({int count = 7}) =>
      _todo('loadDrinkDays');

  @override
  Future<PostureRecord?> requestPostureCheck() => _todo('requestPostureCheck');

  @override
  Future<WaterReading> measureWater({int low = 300, int high = 500}) =>
      _todo('measureWater');

  @override
  Future<VoiceLibrary> loadVoices() => _todo('loadVoices');

  @override
  Future<VoiceClip> addVoice(VoiceDraft draft) => _todo('addVoice');

  @override
  Future<void> selectVoice(VoiceScene scene, String id) => _todo('selectVoice');

  @override
  Future<void> resetVoice(VoiceScene scene) => _todo('resetVoice');

  @override
  Future<ReminderSummary> loadReminderSummary() => _todo('loadReminderSummary');
}
