import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_bottle/services/api/app_api_client.dart';
import 'package:smart_bottle/config/api_config.dart';

void main() {
  test('debug live view reports computer fallback and subsequent failure', () async {
    var count = 0;
    final client = AppApiClient(client: MockClient((request) async {
      expect(request.url.queryParameters['debug_camera'], 'true');
      expect(request.url.queryParameters['device_id'], 's3');
      if (++count == 1) {
        return http.Response.bytes([255, 216, 255, 217], 200,
            headers: {'X-Camera-Source': 'computer'});
      }
      return http.Response('{"detail":"camera_unavailable"}', 503);
    }));
    expect((await client.cameraFrame('s3')).source, 'computer');
    final failed = await client.cameraFrame('s3');
    expect(failed.bytes, isNull);
    expect(failed.error, 'camera_unavailable');
  });

  test('MQTT follows LAN host and preserves production broker', () {
    const supplied = 'ws://old.local:8082/mqtt';
    expect(ApiConfig.realtimeUrl(supplied), ApiConfig.lanEnabled
        ? 'ws://${ApiConfig.activeHost}:8082/mqtt' : supplied);
  });

  test('cameraFrame surfaces X-Camera-Source and backend 409 detail', () async {
    var count = 0;
    final client = AppApiClient(client: MockClient((request) async {
      expect(request.url.path, '/api/v1/app/posture/live');
      expect(request.url.queryParameters['device_id'], 'cup-01');
      switch (++count) {
        case 1:
          return http.Response.bytes(
            [255, 216, 255, 217],
            200,
            headers: {'X-Camera-Source': 'camera'},
          );
        case 2:
          return http.Response.bytes([255, 216, 255, 217], 200);
        default:
          // 409 中文 detail（关联摄像头未配置 IP 等）需要原样带回给 UI。
          return http.Response.bytes(
            utf8.encode(jsonEncode({'detail': '关联摄像头尚未上报 IP，请稍后重试'})),
            409,
          );
      }
    }));

    final camera = await client.cameraFrame('cup-01');
    expect(camera.bytes, isNotNull);
    expect(camera.source, 'camera');
    expect(camera.error, isEmpty);

    // 没有 X-Camera-Source 时仍按旧约定视为板载。
    final board = await client.cameraFrame('cup-01');
    expect(board.source, 'board');

    final conflict = await client.cameraFrame('cup-01');
    expect(conflict.bytes, isNull);
    expect(conflict.source, isEmpty);
    expect(conflict.error, '关联摄像头尚未上报 IP，请稍后重试');
  });
}
