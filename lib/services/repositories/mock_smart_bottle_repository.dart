import 'dart:math';

import '../../config/app_config.dart';
import '../../models/app_settings.dart';
import '../../models/app_snapshot.dart';
import '../../models/device.dart';
import '../../models/device_option.dart';
import '../../models/drink.dart';
import '../../models/posture.dart';
import '../../models/reminder.dart';
import '../../models/voice.dart';
import '../../models/water.dart';
import '../clock.dart';
import '../mock/mock_seed.dart';
import 'smart_bottle_repository.dart';

class MockSmartBottleRepository implements SmartBottleRepository {
  MockSmartBottleRepository({
    this.clock = const SystemClock(),
    this.measureDelay = AppConfig.mockMeasureSuccess,
    Random? random,
  }) : _random = random ?? Random();

  final Clock clock;
  final Duration measureDelay;
  final Random _random;

  @override
  Future<AppSnapshot> loadSnapshot() async {
    return MockSeed.snapshot(clock: clock);
  }

  @override
  Future<List<DeviceOption>> listDevices() async {
    return const [
      DeviceOption(
        id: 'demo-01',
        name: '托盘 demo-01',
        model: 'desk-dock-s3',
        online: true,
        lastSeenLabel: '3 秒前',
        weightG: 412,
        tdsPpm: 138,
        batteryPct: 86,
      ),
    ];
  }

  @override
  Future<AppSettings> saveSettings(AppSettings settings) async => settings;

  @override
  Future<Device> bindDevice(
    Device device, {
    String ssid = '',
    String? bindCode,
  }) async {
    return device.copyWith(paired: true, online: true, ssid: ssid);
  }

  @override
  Future<Device> unbindDevice() async {
    return Device.demo.copyWith(paired: false, online: false);
  }

  @override
  Future<List<DrinkDay>> loadDrinkDays({int count = 7}) async {
    final days = MockSeed.drinkDays(clock.now());
    return days.length <= count ? days : days.sublist(days.length - count);
  }

  @override
  Future<PostureRecord?> requestPostureCheck() async {
    final roll = _random.nextInt(100);
    final now = clock.now();
    if (roll < 12) return null;
    if (roll < 50) {
      return PostureRecord(
        time: now,
        result: PostureResult.slouch,
        score: 50 + _random.nextInt(14),
        confidence: 0.9,
      );
    }
    return PostureRecord(
      time: now,
      result: PostureResult.upright,
      score: 82 + _random.nextInt(14),
      confidence: 0.9,
    );
  }

  @override
  Future<WaterReading> measureWater({int low = 300, int high = 500}) async {
    await Future<void>.delayed(measureDelay);
    final ppm = 120 + _random.nextInt(430);
    return WaterReading(
      time: clock.now(),
      ppm: ppm,
      grade: WaterGrade.fromPpm(ppm, low: low, high: high),
    );
  }

  @override
  Future<VoiceLibrary> loadVoices() async => VoiceLibrary.defaults();

  @override
  Future<VoiceClip> addVoice(VoiceDraft draft) async {
    final now = clock.now();
    final name = draft.clipName.isNotEmpty
        ? draft.clipName
        : switch (draft.source) {
            VoiceSource.text =>
              draft.text.length > 10
                  ? '${draft.text.substring(0, 10)}…'
                  : draft.text,
            VoiceSource.recording =>
              '录音 ${now.month.toString().padLeft(2, '0')}-'
                  '${now.day.toString().padLeft(2, '0')} '
                  '${now.hour.toString().padLeft(2, '0')}:'
                  '${now.minute.toString().padLeft(2, '0')}',
            VoiceSource.upload => '上传音频',
            VoiceSource.builtin => '内置语音',
          };
    return VoiceClip(
      id: 'clip_${now.microsecondsSinceEpoch}',
      name: name.isEmpty ? '新语音' : name,
      source: draft.source,
      durationSeconds: draft.durationSeconds,
      subtitle: draft.source.label,
      createdAt: now,
    );
  }

  @override
  Future<void> selectVoice(VoiceScene scene, String id) async {}

  @override
  Future<void> resetVoice(VoiceScene scene) async {}

  @override
  Future<void> removeVoice(VoiceScene scene, String id) async {}

  @override
  Future<ReminderSummary> loadReminderSummary() async {
    return MockSeed.reminderSummary(clock.now());
  }
}
