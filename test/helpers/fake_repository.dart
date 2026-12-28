import 'dart:math';
import 'dart:typed_data';

import 'package:smart_bottle/models/app_settings.dart';
import 'package:smart_bottle/models/app_snapshot.dart';
import 'package:smart_bottle/models/device.dart';
import 'package:smart_bottle/models/device_option.dart';
import 'package:smart_bottle/models/drink.dart';
import 'package:smart_bottle/models/posture.dart';
import 'package:smart_bottle/models/reminder.dart';
import 'package:smart_bottle/models/voice.dart';
import 'package:smart_bottle/models/water.dart';
import 'package:smart_bottle/services/clock.dart';
import 'package:smart_bottle/services/repositories/smart_bottle_repository.dart';

import 'fake_seed.dart';

/// 测试用仓库：提供确定的数据，不参与产品构建。
class FakeSmartBottleRepository implements SmartBottleRepository {
  FakeSmartBottleRepository({
    this.clock = const SystemClock(),
    this.measureDelay = Duration.zero,
    this.seedDevice = FakeSeed.device,
    Random? random,
  }) : _random = random ?? Random();

  final Clock clock;
  final Duration measureDelay;
  final Device seedDevice;
  final Random _random;

  @override
  Future<AppSnapshot> loadSnapshot() async {
    return FakeSeed.snapshot(clock: clock, device: seedDevice);
  }

  @override
  Future<List<DeviceOption>> listDevices() async {
    return const [
      DeviceOption(
        id: 'test-01',
        name: '托盘 test-01',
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
  Future<String> requestClaimCode(String deviceId) async {
    return '认领码已发送到账号邮箱';
  }

  @override
  Future<Device> claimAuto(String deviceId) async {
    return seedDevice.copyWith(id: deviceId, paired: true, online: true);
  }

  @override
  Future<Device> unbindDevice() async => Device.unpaired;

  @override
  Future<List<DrinkDay>> loadDrinkDays({int count = 7}) async {
    final days = FakeSeed.drinkDays(clock.now());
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
  Future<List<PostureFrame>> loadPostureFrames({int limit = 10}) async => [];

  @override
  Future<Uint8List?> postureFrameImage(int frameId) async => null;

  @override
  Future<Uint8List?> postureLiveImage() async => null;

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
  Future<int> tareWeight() async => 0;

  @override
  Future<int> calibrateWeight(double knownG) async => knownG.round();

  @override
  Future<VoiceLibrary> loadVoices() async => FakeSeed.voices;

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
            VoiceSource.recording => '录音',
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
  Future<VoiceClip> uploadRecordedVoice(VoiceDraft draft, Uint8List wav) {
    return addVoice(draft);
  }

  @override
  Future<Uint8List?> voiceAudio(String clipId) async => null;

  @override
  Future<VoiceClip> renameVoice(String clipId, String name) async {
    for (final clips in FakeSeed.voices.clips.values) {
      for (final clip in clips) {
        if (clip.id == clipId) return clip.copyWith(name: name);
      }
    }
    return VoiceClip(
      id: clipId,
      name: name,
      source: VoiceSource.recording,
      durationSeconds: 0,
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
    return FakeSeed.reminderSummary(clock.now());
  }
}
