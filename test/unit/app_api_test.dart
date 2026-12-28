import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_bottle/config/api_config.dart';
import 'package:smart_bottle/models/app_settings.dart';
import 'package:smart_bottle/models/app_snapshot.dart';
import 'package:smart_bottle/models/remote_state.dart';
import 'package:smart_bottle/models/voice.dart';
import 'package:smart_bottle/services/api/app_api_client.dart';

void main() {
  test('AppSettings snake_case roundtrip keeps local onboarding', () {
    const local = AppSettings(onboardingCompleted: true, drinkGoal: 6);
    final api = const AppSettings(drinkGoal: 6).toApiJson();
    final parsed = AppSettings.fromApiJson(api, fallback: local);
    expect(parsed.drinkGoal, 6);
    expect(parsed.onboardingCompleted, true);
    expect(parsed.waterLow, 300);
  });

  test('bootstrap and state JSON map to models', () {
    final snapshot = AppSnapshot.fromBootstrapJson({
      'server_time': '2026-12-06T14:00:00Z',
      'user': {'name': '王鱼'},
      'device': {
        'id': 'sim-dock-01',
        'name': '桌面基座',
        'model': 'desk-dock-s3',
        'online': true,
        'weight_g': 412,
        'signal': '强',
        'last_heartbeat_label': '3 秒前',
      },
      'settings': {'drink_goal': 8},
      'drink_days': [
        {
          'date': '2026-12-06',
          'goal_at_day': 8,
          'events': [
            {'time': '2026-12-06T10:00:00Z', 'type': 'drank', 'amount_ml': 120},
          ],
        },
      ],
      'posture_today': {
        'date': '2026-12-06',
        'records': [
          {
            'time': '2026-12-06T10:01:00Z',
            'result': 'upright',
            'score': 88,
            'confidence': 0.9,
          },
        ],
      },
      'water_readings': [
        {'time': '2026-12-06T10:02:00Z', 'ppm': 138, 'grade': 'good'},
      ],
      'voices': {
        'clips': {
          'drink': [
            {
              'id': 'clip-1',
              'name': '内置',
              'source': 'builtin',
              'duration_seconds': 8.2,
            },
          ],
          'posture': [],
        },
        'current_ids': {'drink': 'clip-1'},
      },
      'reminder': {
        'today_count': 2,
        'last_at_label': '14:02',
        'last_scene_label': '喝水',
        'next_at_label': '15:00',
      },
    }, settingsFallback: const AppSettings(onboardingCompleted: true));
    expect(snapshot.device.weightG, 412);
    expect(snapshot.drinkDays.single.events.single.amountMl, 120);
    expect(snapshot.postureToday.records.single.result.label, '坐姿良好');
    expect(snapshot.waterReadings.single.grade.label, '优');
    expect(snapshot.voices.currentIds.keys, contains(VoiceScene.drink));
    expect(snapshot.reminder.todayCount, 2);
    expect(snapshot.settings.onboardingCompleted, true);

    final state = RemoteState.fromJson({
      'ts': '2026-12-06T14:00:01Z',
      'today_date': '2026-12-06',
      'device': {'id': 'sim-dock-01', 'online': true, 'weight_g': 400},
      'drink_events': [
        {'time': '2026-12-06T13:59:00Z', 'type': 'drank', 'amount_ml': 90},
      ],
      'posture_records': <dynamic>[],
      'water_readings': <dynamic>[],
      'reminder': {'today_count': 0, 'next_at_label': '15:00'},
    });
    expect(state.device.id, 'sim-dock-01');
    expect(state.drinkEvents.single.amountMl, 90);
    expect(state.todayDate, '2026-12-06');
  });

  test('bootstrap and realtime state carry model, firmware and camera', () {
    final camera = {
      'id': 'cam-01',
      'name': 'SB-CAM-01',
      'model': 'camera-v1',
      'online': true,
      'fw_version': '0.1.0',
      'ip_address': '192.168.3.50',
      'last_seen_at': '2026-12-28T06:00:00Z',
    };
    final snapshot = AppSnapshot.fromBootstrapJson({
      'device': {
        'id': 'cup-01',
        'name': '水杯',
        'model': 'bottle-v2',
        'fw_version': '2.0.1',
        'online': true,
        'camera': camera,
      },
    }, settingsFallback: const AppSettings());
    expect(snapshot.device.model, 'bottle-v2');
    expect(snapshot.device.fwVersion, '2.0.1');
    expect(snapshot.device.camera?.id, 'cam-01');
    expect(snapshot.device.camera?.online, isTrue);
    expect(snapshot.device.camera?.fwVersion, '0.1.0');
    expect(snapshot.device.camera?.ipAddress, '192.168.3.50');
    expect(snapshot.device.cameraMatchDeviceId, 'cam-01');

    final state = RemoteState.fromJson({
      'ts': '2026-12-28T06:00:01Z',
      'today_date': '2026-12-28',
      'device': {
        'id': 'cup-01',
        'model': 'bottle-v2',
        'fw_version': '2.0.1',
        'camera': {
          'id': 'cam-01',
          'name': 'SB-CAM-01',
          'model': 'camera-v1',
          'online': false,
          'fw_version': '0.1.0',
          'ip_address': '192.168.3.50',
        },
      },
      'drink_events': <dynamic>[],
      'posture_records': <dynamic>[],
      'water_readings': <dynamic>[],
      'reminder': {'today_count': 0, 'next_at_label': '15:00'},
    });
    expect(state.device.model, 'bottle-v2');
    expect(state.device.camera?.id, 'cam-01');
    expect(state.device.camera?.online, isFalse);
    expect(state.device.camera?.ipAddress, '192.168.3.50');

    // 摄像头解绑后后端下发 camera = null，实时状态里也要能清掉旧关联。
    final unbound = RemoteState.fromJson({
      'ts': '2026-12-28T06:00:02Z',
      'today_date': '2026-12-28',
      'device': {
        'id': 'cup-01',
        'model': 'bottle-v2',
        'fw_version': '2.0.1',
        'camera': null,
      },
      'drink_events': <dynamic>[],
      'posture_records': <dynamic>[],
      'water_readings': <dynamic>[],
      'reminder': {'today_count': 0, 'next_at_label': '15:00'},
    });
    expect(unbound.device.camera, isNull);
    expect(unbound.device.hasSeparateCamera, isFalse);
  });

  test('AppApiClient sends bearer token and parses responses', () async {
    final requests = <http.Request>[];
    final client = AppApiClient(
      baseUrl: 'http://test/api/v1',
      token: 'test-token',
      client: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/app/devices')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode([
                {
                  'id': 'sim-dock-01',
                  'name': '桌面基座',
                  'model': 'desk-dock-s3',
                  'online': true,
                  'weight_g': 412,
                },
              ]),
            ),
            200,
          );
        }
        if (request.url.path.endsWith('/app/water/measure')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'time': '2026-12-06T14:00:00Z',
                'ppm': 168,
                'grade': 'good',
              }),
            ),
            200,
          );
        }
        if (request.url.path.endsWith('/app/weight/tare')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ok': true,
                'weight_g': 0,
                'offset': 414186,
              }),
            ),
            200,
          );
        }
        if (request.url.path.endsWith('/app/weight/calibrate')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'ok': true,
                'weight_g': 200,
                'scale': 401.39,
                'offset': 414186,
              }),
            ),
            200,
          );
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({'detail': '未授权'})),
          401,
        );
      }),
    );

    final devices = await client.listDevices();
    expect(devices.single.id, 'sim-dock-01');
    expect(requests.single.headers['Authorization'], 'Bearer test-token');

    final reading = await client.measureWater('sim-dock-01');
    expect(reading.ppm, 168);
    expect(reading.grade.label, '优');

    final tared = await client.tareWeight('sim-dock-01');
    expect(tared, 0);
    final calibrated = await client.calibrateWeight(
      'sim-dock-01',
      knownG: 200,
    );
    expect(calibrated, 200);
    expect(requests.last.url.path, '/api/v1/app/weight/calibrate');
    expect(jsonDecode(requests.last.body), {
      'device_id': 'sim-dock-01',
      'known_g': 200.0,
    });
  });

  test('AppApiClient surfaces server detail on errors', () async {
    final client = AppApiClient(
      baseUrl: 'http://test/api/v1',
      token: 'bad',
      client: MockClient((request) async {
        return http.Response.bytes(
          utf8.encode(jsonEncode({'detail': '设备离线，测不了'})),
          409,
        );
      }),
    );
    await expectLater(
      client.measureWater('sim-dock-01'),
      throwsA(
        isA<AppApiException>()
            .having((error) => error.message, 'message', '设备离线，测不了')
            .having((error) => error.statusCode, 'status', 409),
      ),
    );
  });

  test('ApiConfig derives a WebSocket URL from host/port', () {
    expect(ApiConfig.mqttWsUrl, startsWith('ws://127.0.0.1:8080/mqtt'));
  });
}
