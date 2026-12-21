import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bottle/services/camera/lan_camera_client.dart';

void main() {
  group('LanCameraClient host normalization & validation', () {
    test('normalizes bare IP, URL with scheme, path, and non-default port', () {
      expect(LanCameraClient.normalizeHost('192.168.3.183'), '192.168.3.183');
      expect(
        LanCameraClient.normalizeHost('  http://192.168.3.183/jpg  '),
        '192.168.3.183',
      );
      expect(
        LanCameraClient.normalizeHost('http://192.168.3.183:80/status'),
        '192.168.3.183',
      );
      expect(
        LanCameraClient.normalizeHost('http://192.168.3.183:8081/jpg'),
        '192.168.3.183:8081',
      );
    });

    test('validates IPv4 and rejects invalid strings', () {
      expect(LanCameraClient.isValidHost('192.168.3.183'), isTrue);
      expect(LanCameraClient.isValidHost('http://192.168.3.183:8080'), isTrue);
      expect(LanCameraClient.isValidHost(''), isFalse);
      expect(LanCameraClient.isValidHost('   '), isFalse);
      expect(LanCameraClient.isValidHost('http://'), isFalse);
    });
  });

  group('LanCameraClient HTTP probing & JPEG fetch', () {
    late HttpServer server;
    const client = LanCameraClient();

    tearDown(() async {
      await server.close(force: true);
    });

    test('probeHost matches firmware 1.0.6 /status with exact device_id', () async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        if (req.uri.path == '/status') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'model': 'smart-bottle-s3',
                'fw_version': '1.0.6',
                'device_id': 'sb_s3_steven',
                'wifi': '192.168.3.183',
                'rssi': -39,
                'psram': 8388608,
                'frames': 12,
                'fps': 0.0,
              }),
            );
        } else if (req.uri.path == '/jpg') {
          req.response
            ..statusCode = 200
            ..headers.set('content-type', 'image/jpeg')
            ..add([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final host = '127.0.0.1:${server.port}';
      final match = await client.probeHost(
        host,
        expectedDeviceId: 'sb_s3_steven',
      );
      expect(match, isNotNull);
      expect(match!.exactDeviceMatch, isTrue);
      expect(match.deviceId, 'sb_s3_steven');
      expect(match.fwVersion, '1.0.6');

      final jpg = await client.fetchJpeg(host);
      expect(jpg, isNotNull);
      expect(jpg!.length, 6);
    });

    test('probeHost stays compatible with firmware 1.0.5 /status shape', () async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'wifi': '192.168.3.183',
              'rssi': -42,
              'psram': 8388608,
              'frames': 5,
              'fps': 0.0,
            }),
          );
        await req.response.close();
      });

      final match = await client.probeHost('127.0.0.1:${server.port}');
      expect(match, isNotNull);
      expect(match!.model, 'smart-bottle-s3');
      expect(match.exactDeviceMatch, isFalse);
    });
  });
}
