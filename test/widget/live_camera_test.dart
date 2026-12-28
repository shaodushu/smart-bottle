import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_bottle/models/device.dart';
import 'package:smart_bottle/providers/camera_provider.dart';
import 'package:smart_bottle/providers/dependency_providers.dart';
import 'package:smart_bottle/services/api/app_api_client.dart';
import 'package:smart_bottle/services/camera/lan_camera_client.dart';

import '../helpers/fake_seed.dart';
import '../helpers/test_harness.dart';

/// 1x1 PNG（后端真实返回 JPEG，但 UI 只关心字节非空；用合法图片避免解码报错）。
final Uint8List _frameBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

/// 测试里不访问真实局域网，只记录扫描参数并返回空结果。
class _RecordingLanCameraClient extends LanCameraClient {
  _RecordingLanCameraClient({this.probeResult, this.fetchResult});

  final LanCameraMatch? probeResult;
  final Uint8List? fetchResult;
  String? lastExpectedDeviceId;
  bool? lastCameraOnly;
  String? lastCurrentHost;
  int discoverCalls = 0;
  int probeCalls = 0;
  String? lastProbeHost;
  String? lastProbeExpectedDeviceId;
  bool? lastProbeCameraOnly;
  int fetchCalls = 0;
  String? lastFetchHost;

  @override
  Future<LanCameraMatch?> discoverOnLan({
    String? expectedDeviceId,
    String? currentHost,
    bool cameraOnly = false,
  }) async {
    discoverCalls += 1;
    lastExpectedDeviceId = expectedDeviceId;
    lastCurrentHost = currentHost;
    lastCameraOnly = cameraOnly;
    return null;
  }

  @override
  Future<LanCameraMatch?> probeHost(
    String host, {
    String? expectedDeviceId,
    bool cameraOnly = false,
    Duration connectTimeout = const Duration(milliseconds: 300),
    Duration readTimeout = const Duration(milliseconds: 800),
  }) async {
    probeCalls += 1;
    lastProbeHost = host;
    lastProbeExpectedDeviceId = expectedDeviceId;
    lastProbeCameraOnly = cameraOnly;
    return probeResult;
  }

  @override
  Future<Uint8List?> fetchJpeg(
    String host, {
    Duration connectTimeout = const Duration(milliseconds: 1500),
    Duration readTimeout = const Duration(seconds: 3),
  }) async {
    fetchCalls += 1;
    lastFetchHost = host;
    return fetchResult;
  }
}

http.Response _jsonError(int status, String detail) {
  return http.Response.bytes(
    utf8.encode(jsonEncode({'detail': detail})),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

Future<TestHarness> _openLiveView(
  WidgetTester tester, {
  required Device device,
  required http.Response Function() response,
  _RecordingLanCameraClient? lan,
  String? cameraHost,
}) async {
  final client = AppApiClient(
    baseUrl: 'http://test/api/v1',
    token: 'test-token',
    client: MockClient((request) async {
      expect(request.url.path, '/api/v1/app/posture/live');
      return response();
    }),
  );
  final harness = await createHarness(
    device: device,
    cameraHost: cameraHost,
    extraOverrides: [
      apiClientProvider.overrideWithValue(client),
      lanCameraClientProvider.overrideWithValue(
        lan ?? _RecordingLanCameraClient(),
      ),
    ],
  );
  addTearDown(harness.container.dispose);
  await tester.pumpWidget(harness.app);
  await tester.pumpAndSettle();
  await tester.tap(find.text('坐姿'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('查看实时画面'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
  await tester.pump(const Duration(milliseconds: 20));
  return harness;
}

/// 关闭弹窗并让路由完成销毁（周期定时器随 dispose 取消），避免残留计时器。
Future<void> _closeLiveView(WidgetTester tester) async {
  await tester.tap(find.text('关闭'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets(
    'source=camera reports the separate camera and scans by camera ID',
    (tester) async {
      final lan = _RecordingLanCameraClient();
      await _openLiveView(
        tester,
        device: FakeSeed.cameraDevice,
        lan: lan,
        response: () => http.Response.bytes(
          _frameBytes,
          200,
          headers: {'X-Camera-Source': 'camera'},
        ),
      );

      // 关联了独立摄像头：扫描用 camera.id 精确匹配，且只接受 camera-v1 回退。
      expect(lan.discoverCalls, 1);
      expect(lan.lastExpectedDeviceId, 'cam-01');
      expect(lan.lastCameraOnly, isTrue);

      expect(find.text('独立摄像头已启动'), findsOneWidget);
      expect(find.textContaining('板载摄像头'), findsNothing);

      await _closeLiveView(tester);
    },
  );

  testWidgets('unbound device still scans by main device ID', (tester) async {
    final lan = _RecordingLanCameraClient();
    await _openLiveView(
      tester,
      device: FakeSeed.device,
      lan: lan,
      response: () => http.Response.bytes(
        _frameBytes,
        200,
        headers: {'X-Camera-Source': 'board'},
      ),
    );

    expect(lan.lastExpectedDeviceId, 'test-01');
    expect(lan.lastCameraOnly, isFalse);
    expect(find.text('板载摄像头已启动'), findsOneWidget);

    await _closeLiveView(tester);
  });

  testWidgets('separate camera init failure uses separate camera copy', (
    tester,
  ) async {
    await _openLiveView(
      tester,
      device: FakeSeed.cameraDevice,
      response: () => _jsonError(503, 'camera_unavailable'),
    );

    expect(find.textContaining('独立摄像头初始化失败'), findsWidgets);
    expect(find.textContaining('板载摄像头'), findsNothing);

    await _closeLiveView(tester);
  });

  testWidgets('all-in-one board init failure keeps board camera copy', (
    tester,
  ) async {
    await _openLiveView(
      tester,
      device: FakeSeed.device,
      response: () => _jsonError(503, 'camera_unavailable'),
    );

    expect(find.textContaining('板载摄像头初始化失败'), findsWidgets);
    expect(find.textContaining('独立摄像头'), findsNothing);

    await _closeLiveView(tester);
  });

  testWidgets('backend 409 detail is shown for separate camera', (
    tester,
  ) async {
    await _openLiveView(
      tester,
      device: FakeSeed.cameraDevice,
      response: () => _jsonError(409, '关联摄像头尚未上报 IP，请稍后重试'),
    );

    expect(find.textContaining('关联摄像头尚未上报 IP，请稍后重试'), findsWidgets);

    await _closeLiveView(tester);
  });

  testWidgets(
    'saved LAN host is validated by camera ID and used before backend',
    (tester) async {
      var backendCalls = 0;
      final lan = _RecordingLanCameraClient(
        probeResult: const LanCameraMatch(
          host: '192.168.3.50',
          deviceId: 'cam-01',
          model: 'camera-v1',
          fwVersion: '0.1.0',
          exactDeviceMatch: true,
        ),
        fetchResult: _frameBytes,
      );
      await _openLiveView(
        tester,
        device: FakeSeed.cameraDevice,
        lan: lan,
        cameraHost: '192.168.3.50',
        response: () {
          backendCalls += 1;
          return _jsonError(503, 'camera_unavailable');
        },
      );

      // 已关联独立摄像头：保存的地址先按摄像头 ID 校验，通过后优先走局域网。
      expect(lan.probeCalls, 1);
      expect(lan.lastProbeHost, '192.168.3.50');
      expect(lan.lastProbeExpectedDeviceId, 'cam-01');
      expect(lan.lastProbeCameraOnly, isTrue);
      expect(lan.discoverCalls, 0);
      expect(lan.fetchCalls, greaterThanOrEqualTo(1));
      expect(lan.lastFetchHost, '192.168.3.50');
      expect(backendCalls, 0);
      expect(find.text('独立摄像头已启动'), findsOneWidget);
      expect(find.textContaining('板载摄像头'), findsNothing);

      await _closeLiveView(tester);
    },
  );

  testWidgets(
    'saved host pointing at the water cup is cleared and falls back',
    (tester) async {
      final lan = _RecordingLanCameraClient(); // probe/fetch 都匹配不到摄像头
      final harness = await _openLiveView(
        tester,
        device: FakeSeed.cameraDevice,
        lan: lan,
        cameraHost: '192.168.3.10',
        response: () => http.Response.bytes(
          _frameBytes,
          200,
          headers: {'X-Camera-Source': 'camera'},
        ),
      );

      // 旧地址（例如水杯主设备）校验不通过：清除并重新按摄像头 ID 扫描，
      // 不会误把一体板 /jpg 当独立摄像头画面。
      expect(lan.probeCalls, 1);
      expect(lan.lastProbeExpectedDeviceId, 'cam-01');
      expect(lan.lastProbeCameraOnly, isTrue);
      expect(lan.fetchCalls, 0);
      expect(lan.discoverCalls, 1);
      expect(lan.lastExpectedDeviceId, 'cam-01');
      expect(lan.lastCameraOnly, isTrue);
      expect(harness.container.read(cameraHostProvider), isNull);
      expect(find.text('独立摄像头已启动'), findsOneWidget);

      await _closeLiveView(tester);
    },
  );
}
