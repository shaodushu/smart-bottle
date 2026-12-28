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
}
