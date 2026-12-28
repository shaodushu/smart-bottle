import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bottle/models/device.dart';
import 'package:smart_bottle/models/drink.dart';
import 'package:smart_bottle/models/posture.dart';
import 'package:smart_bottle/models/reminder.dart';
import 'package:smart_bottle/models/time_range.dart';
import 'package:smart_bottle/models/voice.dart';
import 'package:smart_bottle/models/water.dart';
import '../helpers/fake_seed.dart';

void main() {
  group('Device water level', () {
    test('remaining clamps to 0..capacity', () {
      expect(FakeSeed.device.copyWith(weightG: 120).waterRemainingMl, 120);
      expect(FakeSeed.device.copyWith(weightG: -5).waterRemainingMl, 0);
      expect(FakeSeed.device.copyWith(weightG: 600).waterRemainingMl, 500);
      expect(FakeSeed.device.bottleCapacityMl, 500);
    });
  });

  group('Device hardware info & separate camera', () {
    test('fromApiJson parses model, firmware and camera', () {
      final device = Device.fromApiJson({
        'id': 'cup-01',
        'name': '水杯 01',
        'online': true,
        'model': 'bottle-v2',
        'fw_version': '2.0.1',
        'camera': {
          'id': 'cam-01',
          'name': 'SB-CAM-01',
          'model': 'camera-v1',
          'online': true,
          'fw_version': '0.1.0',
          'ip_address': '192.168.3.50',
          'last_seen_at': '2026-12-28T06:00:00Z',
        },
      });
      expect(device.model, 'bottle-v2');
      expect(device.modelLabel, '智能水杯 v2');
      expect(device.fwVersion, '2.0.1');
      expect(device.firmwareLabel, 'v2.0.1');
      expect(device.specLabel, '型号 智能水杯 v2 · 固件 v2.0.1');
      expect(device.hasSeparateCamera, isTrue);
      expect(device.cameraMatchDeviceId, 'cam-01');

      final camera = device.camera!;
      expect(camera.id, 'cam-01');
      expect(camera.name, 'SB-CAM-01');
      expect(camera.model, 'camera-v1');
      expect(camera.modelLabel, '独立摄像头');
      expect(camera.online, isTrue);
      expect(camera.fwVersion, '0.1.0');
      expect(camera.firmwareLabel, 'v0.1.0');
      expect(camera.ipAddress, '192.168.3.50');
      expect(camera.lastSeenAt?.toUtc(), DateTime.utc(2026, 12, 28, 6));
    });

    test('fromApiJson tolerates missing/null camera and old fields', () {
      final legacy = Device.fromApiJson({'id': 'cup-01', 'online': true});
      expect(legacy.camera, isNull);
      expect(legacy.hasSeparateCamera, isFalse);
      expect(legacy.model, '');
      expect(legacy.fwVersion, '');
      expect(legacy.specLabel, '');
      expect(legacy.cameraMatchDeviceId, 'cup-01');

      final unbound = Device.fromApiJson({
        'id': 'cup-01',
        'model': 'smart-bottle-s3',
        'fw_version': '1.0.9',
        'camera': null,
      });
      expect(unbound.camera, isNull);
      expect(unbound.hasSeparateCamera, isFalse);
      expect(unbound.cameraMatchDeviceId, 'cup-01');
      expect(unbound.modelLabel, '智能水杯 v1');
      expect(unbound.firmwareLabel, 'v1.0.9');

      // 后端 camera 对象里的 fw_version/ip_address 可能为 null。
      final camera = DeviceCamera.fromApiJson({
        'id': 'cam-02',
        'fw_version': null,
        'ip_address': null,
      });
      expect(camera.fwVersion, '');
      expect(camera.ipAddress, '');
      expect(camera.online, isFalse);

      // 空 ID 或类型不对的 camera 视作未关联，不能拿空 ID 当期望设备。
      final emptyCamera = Device.fromApiJson({
        'id': 'cup-01',
        'camera': {'id': ''},
      });
      expect(emptyCamera.hasSeparateCamera, isFalse);
      expect(emptyCamera.cameraMatchDeviceId, 'cup-01');
      expect(
        Device.fromApiJson({'id': 'cup-01', 'camera': 'not-a-map'}).camera,
        isNull,
      );
    });

    test('local cache JSON roundtrip keeps camera and stays backward compatible', () {
      final device = Device.fromJson({
        'id': 'cup-01',
        'name': '水杯',
        'paired': true,
        'model': 'bottle-v2',
        'fwVersion': '2.0.1',
        'camera': {
          'id': 'cam-01',
          'name': 'SB-CAM-01',
          'model': 'camera-v1',
          'online': true,
          'fwVersion': '0.1.0',
          'ipAddress': '192.168.3.50',
          'lastSeenAt': '2026-12-28T06:00:00.000Z',
        },
      });
      expect(device.camera, isNotNull);
      final restored = Device.fromJson(device.toJson());
      expect(restored.camera, device.camera);
      expect(restored.model, 'bottle-v2');
      expect(restored.fwVersion, '2.0.1');

      // 旧缓存（没有 model/fwVersion/camera 字段）照常读取。
      final oldCache = Device.fromJson({
        'id': 'old-01',
        'name': '旧缓存',
        'online': true,
        'weightG': 100,
        'paired': true,
      });
      expect(oldCache.model, '');
      expect(oldCache.fwVersion, '');
      expect(oldCache.camera, isNull);
      expect(oldCache.id, 'old-01');
    });

    test('copyWith keeps camera and supports clearing it', () {
      final base = Device.fromApiJson({
        'id': 'cup-01',
        'model': 'bottle-v2',
        'fw_version': '2.0.1',
        'camera': {'id': 'cam-01', 'model': 'camera-v1', 'online': true},
      });
      final updated = base.copyWith(weightG: 200);
      expect(updated.camera, base.camera);
      expect(updated.weightG, 200);
      expect(updated.model, 'bottle-v2');
      final cleared = base.copyWith(camera: null);
      expect(cleared.camera, isNull);
      expect(cleared.hasSeparateCamera, isFalse);
      expect(cleared.model, 'bottle-v2');
    });

    test('hardware model and firmware labels', () {
      expect(hardwareModelLabel('smart-bottle-s3'), '智能水杯 v1');
      expect(hardwareModelLabel('bottle-v2'), '智能水杯 v2');
      expect(hardwareModelLabel('camera-v1'), '独立摄像头');
      expect(hardwareModelLabel(''), '');
      expect(firmwareVersionLabel('1.0.9'), 'v1.0.9');
      expect(firmwareVersionLabel('v0.1.0'), 'v0.1.0');
      expect(firmwareVersionLabel(''), '');
    });
  });

  group('WaterGrade', () {
    test('300/500 boundaries', () {
      expect(WaterGrade.fromPpm(299), WaterGrade.good);
      expect(WaterGrade.fromPpm(300), WaterGrade.medium);
      expect(WaterGrade.fromPpm(500), WaterGrade.medium);
      expect(WaterGrade.fromPpm(501), WaterGrade.bad);
    });
  });

  group('TimeRange', () {
    test('merge overlapping ranges', () {
      final merged = mergeTimeRanges(const [
        TimeRange(startMinute: 9 * 60, endMinute: 12 * 60),
        TimeRange(startMinute: 11 * 60, endMinute: 14 * 60),
        TimeRange(startMinute: 15 * 60, endMinute: 18 * 60),
      ]);
      expect(merged, const [
        TimeRange(startMinute: 9 * 60, endMinute: 14 * 60),
        TimeRange(startMinute: 15 * 60, endMinute: 18 * 60),
      ]);
    });

    test('rejects zero-length and reversed ranges', () {
      expect(
        const TimeRange(startMinute: 600, endMinute: 600).isValid,
        isFalse,
      );
      expect(
        const TimeRange(startMinute: 700, endMinute: 600).isValid,
        isFalse,
      );
      expect(
        const TimeRange(startMinute: 600, endMinute: 700).contains(650),
        isTrue,
      );
    });
  });

  group('DrinkDay', () {
    test('only drank events count', () {
      final day = DrinkDay(
        date: DateTime(2026, 12, 5),
        goalAtDay: 8,
        events: [
          DrinkEvent(
            time: DateTime(2026, 12, 5, 9),
            type: DrinkEventType.drank,
            amountMl: 120,
          ),
          DrinkEvent(
            time: DateTime(2026, 12, 5, 10),
            type: DrinkEventType.missed,
          ),
          DrinkEvent(
            time: DateTime(2026, 12, 5, 11),
            type: DrinkEventType.refill,
          ),
          DrinkEvent(
            time: DateTime(2026, 12, 5, 12),
            type: DrinkEventType.away,
            awayMinutes: 34,
          ),
        ],
      );
      expect(day.drankCount, 1);
      expect(day.totalMl, 120);
    });
  });

  group('PostureDay', () {
    test('stats exclude low-confidence upright from upright count', () {
      final day = PostureDay(
        date: DateTime(2026, 12, 5),
        records: [
          PostureRecord(
            time: DateTime(2026, 12, 5, 10),
            result: PostureResult.upright,
            score: 92,
            confidence: 0.9,
          ),
          PostureRecord(
            time: DateTime(2026, 12, 5, 11),
            result: PostureResult.slouch,
            score: 58,
            confidence: 0.9,
          ),
          PostureRecord(
            time: DateTime(2026, 12, 5, 12),
            result: PostureResult.upright,
            score: 50,
            confidence: 0.5,
          ),
        ],
      );
      expect(day.checks, 3);
      expect(day.uprightCount, 1);
      expect(day.avgScore, 67);
      expect(day.recent(2).length, 2);
    });
  });

  group('VoiceLibrary', () {
    test('per-scene limits and reset keep custom clips', () {
      var library = const VoiceLibrary(
        clips: {
          VoiceScene.drink: [
            VoiceClip(id: 'b1', name: 'b1', source: VoiceSource.builtin, durationSeconds: 1),
            VoiceClip(id: 'b2', name: 'b2', source: VoiceSource.builtin, durationSeconds: 1),
            VoiceClip(id: 'b3', name: 'b3', source: VoiceSource.builtin, durationSeconds: 1),
            VoiceClip(id: 'b4', name: 'b4', source: VoiceSource.builtin, durationSeconds: 1),
          ],
          VoiceScene.posture: [
            VoiceClip(id: 'p1', name: 'p1', source: VoiceSource.builtin, durationSeconds: 1),
            VoiceClip(id: 'p2', name: 'p2', source: VoiceSource.builtin, durationSeconds: 1),
          ],
        },
        currentIds: {VoiceScene.drink: 'b1', VoiceScene.posture: 'p1'},
      );
      expect(library.clipsFor(VoiceScene.drink).length, 4);
      expect(library.clipsFor(VoiceScene.posture).length, 2);
      expect(library.canAdd(VoiceScene.drink), isTrue);

      library = library.add(
        VoiceScene.drink,
        const VoiceClip(
          id: 'custom',
          name: '自定义',
          source: VoiceSource.text,
          durationSeconds: 8,
        ),
      );
      expect(library.clipsFor(VoiceScene.drink).length, 5);
      expect(library.canAdd(VoiceScene.drink), isFalse);

      library = library.select(VoiceScene.drink, 'custom');
      expect(library.currentFor(VoiceScene.drink)?.id, 'custom');

      library = library.resetToBuiltin(VoiceScene.drink);
      expect(library.currentFor(VoiceScene.drink)?.isBuiltin, isTrue);
      expect(library.clipsFor(VoiceScene.drink).length, 5);
    });
  });

  group('Reminder gates', () {
    final now = DateTime(2026, 12, 5, 15);
    ReminderGateInput input({
      bool sceneEnabled = true,
      bool muted = false,
      int nowMinute = 10 * 60,
      List<TimeRange> windows = const [
        TimeRange(startMinute: 9 * 60, endMinute: 21 * 60),
      ],
      TimeRange? dnd,
      int todayCount = 2,
      int dailyCap = 8,
      DateTime? lastSpokenAt,
    }) {
      return ReminderGateInput(
        sceneEnabled: sceneEnabled,
        muted: muted,
        nowMinute: nowMinute,
        windows: windows,
        dndRange: dnd,
        todayCount: todayCount,
        dailyCap: dailyCap,
        lastSpokenAt: lastSpokenAt,
        now: now,
      );
    }

    test('allows a normal reminder', () {
      expect(
        evaluateReminderGate(input(lastSpokenAt: DateTime(2026, 12, 5, 14))),
        ReminderGateResult.allowed,
      );
    });

    test('blocks on each of the five gates', () {
      expect(
        evaluateReminderGate(input(sceneEnabled: false)),
        ReminderGateResult.sceneOff,
      );
      expect(
        evaluateReminderGate(input(muted: true)),
        ReminderGateResult.muted,
      );
      expect(
        evaluateReminderGate(input(nowMinute: 8 * 60)),
        ReminderGateResult.outsideWindow,
      );
      expect(
        evaluateReminderGate(
          input(
            dnd: const TimeRange(startMinute: 9 * 60, endMinute: 11 * 60),
          ),
        ),
        ReminderGateResult.doNotDisturb,
      );
      expect(
        evaluateReminderGate(input(todayCount: 8)),
        ReminderGateResult.dailyCapReached,
      );
      expect(
        evaluateReminderGate(
          input(lastSpokenAt: DateTime(2026, 12, 5, 14, 45)),
        ),
        ReminderGateResult.coolingDown,
      );
    });
  });

  group('FakeSeed', () {
    final now = DateTime(2026, 12, 5, 15);

    test('drink seed matches prototype', () {
      final days = FakeSeed.drinkDays(now);
      expect(days.length, 7);
      expect(days.last.drankCount, 4);
      expect(days.last.totalMl, 470);
      expect(days[days.length - 2].isEmpty, isTrue);
    });

    test('posture and water seed match prototype', () {
      final posture = FakeSeed.postureToday(now);
      expect(posture.checks, 7);
      expect(posture.uprightCount, 5);
      expect(posture.avgScore, 79);

      final water = FakeSeed.waterReadings(now);
      expect(water.first.ppm, 138);
      expect(water.first.grade, WaterGrade.good);
    });
  });
}
