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

    Future<HttpServer> startStatusServer(Map<String, dynamic> status) async {
      final bound = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      bound.listen((req) async {
        if (req.uri.path == '/status') {
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(status));
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });
      return bound;
    }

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

    test('probeHost recognizes camera-v1 and matches by camera device ID', () async {
      server = await startStatusServer({
        'model': 'camera-v1',
        'fw_version': '0.1.0',
        'device_id': 'cam-01',
        'wifi': '192.168.3.50',
        'rssi': -41,
        'psram': 8388608,
        'camera_ready': true,
        'frames': 30,
        'fps': 2.0,
      });
      final host = '127.0.0.1:${server.port}';

      final exact = await client.probeHost(
        host,
        expectedDeviceId: 'cam-01',
        cameraOnly: true,
      );
      expect(exact, isNotNull);
      expect(exact!.model, 'camera-v1');
      expect(exact.deviceId, 'cam-01');
      expect(exact.fwVersion, '0.1.0');
      expect(exact.exactDeviceMatch, isTrue);

      // 没有精确命中时，独立摄像头模式只允许 camera-v1 作为回退匹配。
      final fallback = await client.probeHost(
        host,
        expectedDeviceId: 'other-cam',
        cameraOnly: true,
      );
      expect(fallback, isNotNull);
      expect(fallback!.model, 'camera-v1');
      expect(fallback.exactDeviceMatch, isFalse);

      // 普通探测（不区分独立/一体板）也认识 camera-v1。
      final plain = await client.probeHost(host);
      expect(plain, isNotNull);
      expect(plain!.model, 'camera-v1');
    });

    test('cameraOnly rejects the smart-bottle-s3 all-in-one board', () async {
      server = await startStatusServer({
        'model': 'smart-bottle-s3',
        'fw_version': '1.0.9',
        'device_id': 'sb_s3_steven',
        'wifi': '192.168.3.183',
        'rssi': -39,
        'psram': 8388608,
        'frames': 12,
        'fps': 0.0,
      });
      final host = '127.0.0.1:${server.port}';

      // 主设备关联了独立摄像头：扫描时不能把水杯主设备（旧一体板）当摄像头。
      final rejected = await client.probeHost(
        host,
        expectedDeviceId: 'cam-01',
        cameraOnly: true,
      );
      expect(rejected, isNull);

      // 旧一体板逻辑不变：未关联独立摄像头时按主设备 ID 精确匹配，并允许回退。
      final exact = await client.probeHost(
        host,
        expectedDeviceId: 'sb_s3_steven',
      );
      expect(exact, isNotNull);
      expect(exact!.exactDeviceMatch, isTrue);
      expect(exact.model, 'smart-bottle-s3');

      final fallback = await client.probeHost(
        host,
        expectedDeviceId: 'another-bottle',
      );
      expect(fallback, isNotNull);
      expect(fallback!.exactDeviceMatch, isFalse);
      expect(fallback.model, 'smart-bottle-s3');
    });

    test('cameraOnly rejects legacy 1.0.5 status shape', () async {
      server = await startStatusServer({
        'wifi': '192.168.3.183',
        'rssi': -42,
        'psram': 8388608,
        'frames': 5,
        'fps': 0.0,
      });
      final host = '127.0.0.1:${server.port}';

      final rejected = await client.probeHost(
        host,
        expectedDeviceId: 'cam-01',
        cameraOnly: true,
      );
      expect(rejected, isNull);

      // 旧固件仍按旧逻辑识别为 smart-bottle-s3（该固件不上报 device_id，只能回退匹配）。
      final legacy = await client.probeHost(
        host,
        expectedDeviceId: 'sb_s3_steven',
      );
      expect(legacy, isNotNull);
      expect(legacy!.model, 'smart-bottle-s3');
      expect(legacy.exactDeviceMatch, isFalse);
    });

    test('probeHost never treats a bottle-v2 main board as a camera', () async {
      server = await startStatusServer({
        'model': 'bottle-v2',
        'fw_version': '2.0.1',
        'device_id': 'cup-01',
        'wifi': '192.168.3.60',
        'rssi': -40,
        'psram': 8388608,
        // 即使带旧四字段，显式型号为 bottle-v2 也不能被当成摄像头。
        'frames': 0,
        'fps': 0.0,
      });
      final host = '127.0.0.1:${server.port}';

      expect(await client.probeHost(host), isNull);
      expect(
        await client.probeHost(host, expectedDeviceId: 'cup-01'),
        isNull,
      );
      expect(
        await client.probeHost(
          host,
          expectedDeviceId: 'cam-01',
          cameraOnly: true,
        ),
        isNull,
      );
    });

    test('discoverOnLan direct host matches camera-v1 by camera ID', () async {
      server = await startStatusServer({
        'model': 'camera-v1',
        'fw_version': '0.1.0',
        'device_id': 'cam-01',
        'wifi': '192.168.3.50',
        'rssi': -41,
        'psram': 8388608,
        'camera_ready': true,
        'frames': 30,
        'fps': 2.0,
      });
      final host = '127.0.0.1:${server.port}';

      final match = await client.discoverOnLan(
        expectedDeviceId: 'cam-01',
        currentHost: host,
        cameraOnly: true,
      );
      expect(match, isNotNull);
      expect(match!.host, host);
      expect(match.deviceId, 'cam-01');
      expect(match.model, 'camera-v1');
      expect(match.exactDeviceMatch, isTrue);
    });

    test('probeBottle recognizes bottle-v2 and smart-bottle-s3', () async {
      server = await startStatusServer({
        'model': 'bottle-v2',
        'fw_version': '2.0.1',
        'device_id': 'cup-01',
        'wifi': '192.168.3.60',
        'rssi': -40,
        'psram': 8388608,
      });
      final host = '127.0.0.1:${server.port}';
      final v2 = await client.probeBottle(host);
      expect(v2, isNotNull);
      expect(v2!.host, host);
      expect(v2.deviceId, 'cup-01');
      expect(v2.model, 'bottle-v2');
      expect(v2.fwVersion, '2.0.1');

      final s3Server = await startStatusServer({
        'model': 'smart-bottle-s3',
        'fw_version': '1.0.9',
        'device_id': 'cup-02',
      });
      addTearDown(() => s3Server.close(force: true));
      final s3 = await client.probeBottle('127.0.0.1:${s3Server.port}');
      expect(s3, isNotNull);
      expect(s3!.deviceId, 'cup-02');
      expect(s3.model, 'smart-bottle-s3');
      expect(s3.fwVersion, '1.0.9');
    });

    test('probeBottle accepts legacy 1.0.5 shape only with device_id', () async {
      server = await startStatusServer({
        'wifi': '192.168.3.183',
        'rssi': -42,
        'psram': 8388608,
        'frames': 5,
        'fps': 0.0,
        'device_id': 'cup-legacy',
        'fw_version': '1.0.5',
      });
      final legacy = await client.probeBottle('127.0.0.1:${server.port}');
      expect(legacy, isNotNull);
      expect(legacy!.deviceId, 'cup-legacy');
      expect(legacy.model, 'smart-bottle-s3');
      expect(legacy.fwVersion, '1.0.5');

      // 旧四字段但读不到 device_id：无法添加/认领，不能列出。
      final noIdServer = await startStatusServer({
        'wifi': '192.168.3.183',
        'rssi': -42,
        'psram': 8388608,
        'frames': 5,
        'fps': 0.0,
      });
      addTearDown(() => noIdServer.close(force: true));
      expect(
        await client.probeBottle('127.0.0.1:${noIdServer.port}'),
        isNull,
      );
    });

    test('probeBottle excludes camera-v1, other models and invalid IDs', () async {
      server = await startStatusServer({
        'model': 'camera-v1',
        'fw_version': '0.1.0',
        'device_id': 'cam-01',
        'wifi': '192.168.3.50',
        'rssi': -41,
        'psram': 8388608,
        'camera_ready': true,
        'frames': 30,
        'fps': 2.0,
      });
      expect(
        await client.probeBottle('127.0.0.1:${server.port}'),
        isNull,
      );

      final dockServer = await startStatusServer({
        'model': 'desk-dock-s3',
        'device_id': 'dock-01',
      });
      addTearDown(() => dockServer.close(force: true));
      expect(
        await client.probeBottle('127.0.0.1:${dockServer.port}'),
        isNull,
      );

      final badIdServer = await startStatusServer({
        'model': 'bottle-v2',
        'device_id': 'bad id!',
      });
      addTearDown(() => badIdServer.close(force: true));
      expect(
        await client.probeBottle('127.0.0.1:${badIdServer.port}'),
        isNull,
      );
    });

    test('probeBottles lists only cups from a batch', () async {
      final cupA = await startStatusServer({
        'model': 'bottle-v2',
        'fw_version': '2.0.1',
        'device_id': 'cup-a',
      });
      final camera = await startStatusServer({
        'model': 'camera-v1',
        'fw_version': '0.1.0',
        'device_id': 'cam-01',
        'wifi': '192.168.3.50',
        'psram': 8388608,
        'frames': 30,
        'fps': 2.0,
      });
      final cupB = await startStatusServer({
        'model': 'smart-bottle-s3',
        'fw_version': '1.0.9',
        'device_id': 'cup-b',
      });
      addTearDown(() async {
        await cupA.close(force: true);
        await camera.close(force: true);
        await cupB.close(force: true);
      });

      final matches = await client.probeBottles([
        '127.0.0.1:${cupA.port}',
        '127.0.0.1:${camera.port}',
        '127.0.0.1:${cupB.port}',
      ]);

      expect(matches.map((match) => match.deviceId).toSet(), {
        'cup-a',
        'cup-b',
      });
      expect(matches.map((match) => match.model).toSet(), {
        'bottle-v2',
        'smart-bottle-s3',
      });
    });
  });
}
