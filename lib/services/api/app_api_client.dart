import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:http/http.dart' as http;

import '../../config/api_config.dart';
import '../../models/app_settings.dart';
import '../../models/app_snapshot.dart';
import '../../models/auth.dart';
import '../../models/device.dart';
import '../../models/device_option.dart';
import '../../models/drink.dart';
import '../../models/posture.dart';
import '../../models/reminder.dart';
import '../../models/saved_wifi.dart';
import '../../models/voice.dart';
import '../../models/water.dart';

class AppApiException implements Exception {
  const AppApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  bool get isUnauthorized => statusCode == 401;
  bool get isOffline => statusCode == 409;

  @override
  String toString() => message;
}

class AppApiClient {
  AppApiClient({
    http.Client? client,
    String? baseUrl,
    String? token,
    this.onUnauthorized,
  }) : _client = client ?? http.Client(),
       _baseUrlOverride = baseUrl,
       token = token ?? '';

  final http.Client _client;
  final String? _baseUrlOverride;

  /// 每次请求时读取，服务器地址在运行期可随网络切换（见 ApiConfig.resolveHost）。
  String get _baseUrl => _baseUrlOverride ?? ApiConfig.apiBaseUrl;

  /// 401 时通知上层清会话；未带 token 的请求（登录/注册）不触发。
  void Function()? onUnauthorized;

  /// 登录/登出时更新 Bearer token；空串表示匿名。
  String token;

  void close() => _client.close();

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  Uri _uri(String path, [Map<String, String>? query]) {
    return Uri.parse('$_baseUrl$path').replace(queryParameters: query);
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    try {
      return await _sendOnce(method, path, query: query, body: body);
    } on AppApiException {
      rethrow;
    } catch (_) {
      // 连不上时可能是网络/服务器地址变了（电脑在热点与 WiFi 间切换）：
      // 重新探测一次候选地址，变了就用新地址重试。
      if (ApiConfig.lanEnabled &&
          await ApiConfig.resolveHost(force: true, deep: true)) {
        return _sendOnce(method, path, query: query, body: body);
      }
      rethrow;
    }
  }

  Future<dynamic> _sendOnce(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    final request = http.Request(method, _uri(path, query));
    request.headers.addAll(_headers);
    if (body != null) request.body = jsonEncode(body);
    final streamed = await _client
        .send(request)
        .timeout(ApiConfig.requestTimeout);
    final response = await http.Response.fromStream(streamed);
    final bodyText = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 401 && token.isNotEmpty) {
        onUnauthorized?.call();
      }
      var message = '请求失败（${response.statusCode}）';
      try {
        final decoded = jsonDecode(bodyText);
        if (decoded is Map<String, dynamic> && decoded['detail'] is String) {
          message = decoded['detail'] as String;
        }
      } catch (_) {
        // keep the generic message
      }
      throw AppApiException(message, statusCode: response.statusCode);
    }
    if (bodyText.isEmpty) return null;
    return jsonDecode(bodyText);
  }

  Future<List<DeviceOption>> listDevices() async {
    final decoded = await _send('GET', '/app/devices');
    final items = decoded as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(DeviceOption.fromApiJson)
        .toList();
  }

  /// 账号下加密保存的 WiFi（用于下次重新配网时读取）。
  Future<List<SavedWifiConfig>> loadSavedWifi() async {
    final decoded = await _send('GET', '/app/wifi/saved');
    final items = decoded as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(SavedWifiConfig.fromApiJson)
        .toList();
  }

  /// 把 WiFi 密码加密保存到当前账号（服务端 AES-GCM，响应不回显密钥）。
  Future<SavedWifiConfig> saveWifiConfig({
    required String ssid,
    required String password,
  }) async {
    final decoded = await _send(
      'PUT',
      '/app/wifi/saved',
      body: {'ssid': ssid, 'password': password},
    );
    return SavedWifiConfig.fromApiJson(decoded as Map<String, dynamic>);
  }

  /// 用设备 ID + 绑定码绑定设备；返回校验过归属的设备信息。
  Future<Device> bindDevice(String deviceId, String bindCode) async {
    final decoded = await _send(
      'POST',
      '/app/devices/bind',
      body: {'device_id': deviceId, 'bind_code': bindCode},
    );
    return Device.fromApiJson(decoded as Map<String, dynamic>);
  }

  /// 设备联网后申请一次性认领码，后台发送到当前账号邮箱。
  Future<String> requestClaimCode(String deviceId) async {
    final decoded = await _send('POST', '/app/devices/$deviceId/claim-code');
    if (decoded is Map<String, dynamic> && decoded['message'] is String) {
      return decoded['message'] as String;
    }
    return '认领码已发送到账号邮箱';
  }

  /// 配网后自动绑定：设备联网激活且未被绑定 → 直接归属当前账号（免认领码）。
  Future<Device> claimAuto(String deviceId) async {
    final decoded = await _send('POST', '/app/devices/$deviceId/claim-auto');
    return Device.fromApiJson(decoded as Map<String, dynamic>);
  }

  Future<void> unbindDevice(String deviceId) async {
    await _send('DELETE', '/app/devices/$deviceId');
  }

  /// 验证码登录；邮箱未注册时后端会自动创建账号。
  Future<AuthSession> login(String email, String code) async {
    final decoded = await _send(
      'POST',
      '/app/auth/login',
      body: {'email': email, 'code': code},
    );
    return AuthSession.fromJson(decoded as Map<String, dynamic>);
  }

  /// 请求登录验证码；返回有效期秒数。
  Future<int> requestEmailCode(String email) async {
    final decoded = await _send(
      'POST',
      '/app/auth/email-code',
      body: {'email': email},
    );
    final map = decoded as Map<String, dynamic>? ?? const {};
    return (map['expires_in_seconds'] as num?)?.toInt() ?? 600;
  }

  Future<void> logout() async {
    await _send('POST', '/app/auth/logout');
  }

  Future<AuthSession> me() async {
    final decoded = await _send('GET', '/app/auth/me');
    return AuthSession.fromJson(decoded as Map<String, dynamic>);
  }

  Future<Device> getDevice(String deviceId) async {
    final decoded = await _send('GET', '/app/devices/$deviceId');
    return Device.fromApiJson(decoded as Map<String, dynamic>);
  }

  Future<AppSnapshot> bootstrap(
    String deviceId, {
    required AppSettings settingsFallback,
    int? tzOffsetMinutes,
  }) async {
    final decoded = await _send(
      'GET',
      '/app/bootstrap',
      query: {
        'device_id': deviceId,
        if (tzOffsetMinutes != null) 'tz_offset_minutes': '$tzOffsetMinutes',
      },
    );
    return AppSnapshot.fromBootstrapJson(
      decoded as Map<String, dynamic>,
      settingsFallback: settingsFallback,
    );
  }

  Future<AppSettings> saveSettings(
    String deviceId,
    AppSettings settings,
  ) async {
    final decoded = await _send(
      'PUT',
      '/app/settings',
      body: {'device_id': deviceId, 'settings': settings.toApiJson()},
    );
    return AppSettings.fromApiJson(
      decoded as Map<String, dynamic>,
      fallback: settings,
    );
  }

  Future<List<DrinkDay>> loadDrinkDays(String deviceId, {int count = 7}) async {
    final decoded = await _send(
      'GET',
      '/app/drink/days',
      query: {
        'device_id': deviceId,
        'count': '$count',
        'tz_offset_minutes': '$_tzOffset',
      },
    );
    final items = decoded as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(DrinkDay.fromApiJson)
        .toList();
  }

  Future<List<WaterReading>> loadWater(
    String deviceId, {
    int limit = 20,
  }) async {
    final decoded = await _send(
      'GET',
      '/app/water',
      query: {'device_id': deviceId, 'limit': '$limit'},
    );
    final items = decoded as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(WaterReading.fromApiJson)
        .toList();
  }

  Future<WaterReading> measureWater(
    String deviceId, {
    int low = 300,
    int high = 500,
  }) async {
    final decoded = await _send(
      'POST',
      '/app/water/measure',
      body: {'device_id': deviceId, 'low': low, 'high': high},
    );
    return WaterReading.fromApiJson(decoded as Map<String, dynamic>);
  }

  Future<int> tareWeight(String deviceId) async {
    final decoded = await _send(
      'POST',
      '/app/weight/tare',
      body: {'device_id': deviceId},
    );
    return _weightFromResponse(decoded);
  }

  Future<int> calibrateWeight(String deviceId, {required double knownG}) async {
    final decoded = await _send(
      'POST',
      '/app/weight/calibrate',
      body: {'device_id': deviceId, 'known_g': knownG},
    );
    return _weightFromResponse(decoded);
  }

  int _weightFromResponse(dynamic decoded) {
    if (decoded is Map<String, dynamic>) {
      return (decoded['weight_g'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  Future<PostureDay> loadPosture(String deviceId) async {
    final decoded = await _send(
      'GET',
      '/app/posture',
      query: {'device_id': deviceId, 'tz_offset_minutes': '$_tzOffset'},
    );
    return PostureDay.fromApiJson(decoded as Map<String, dynamic>);
  }

  Future<PostureRecord?> requestPostureCheck(String deviceId) async {
    final decoded = await _send(
      'POST',
      '/app/posture/check',
      body: {'device_id': deviceId},
    );
    final record = (decoded as Map<String, dynamic>)['record'];
    if (record is! Map<String, dynamic>) return null;
    return PostureRecord.fromApiJson(record);
  }

  /// 最近识别到人时的画面（最多 10 张，新的在前）。
  Future<List<PostureFrame>> loadPostureFrames(
    String deviceId, {
    int limit = 10,
  }) async {
    final decoded = await _send(
      'GET',
      '/app/posture/frames',
      query: {'device_id': deviceId, 'limit': '$limit'},
    );
    final items = decoded as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(PostureFrame.fromApiJson)
        .toList();
  }

  /// 实时画面 JPEG 字节（后端代拉设备摄像头 /jpg，约 1 秒一帧）。
  Future<Uint8List?> fetchPostureLive(String deviceId) async =>
      (await cameraFrame(deviceId)).bytes;

  Future<({Uint8List? bytes, String source, String error})> cameraFrame(String deviceId) async {
    final request = http.Request(
      'GET',
      _uri('/app/posture/live', {'device_id': deviceId, if (kDebugMode) 'debug_camera': 'true'}),
    );
    if (token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    final streamed = await _client
        .send(request)
        .timeout(ApiConfig.requestTimeout);
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode != 200) {
      // 503 的 detail 是错误码（camera_unavailable 等）；409 等是后端中文说明
      // （例如关联摄像头未配置 IP），都解析出来交给实时画面展示/映射。
      var detail = '';
      try {
        final decoded = jsonDecode(
          utf8.decode(response.bodyBytes, allowMalformed: true),
        );
        if (decoded is Map<String, dynamic> && decoded['detail'] is String) {
          detail = decoded['detail'] as String;
        }
      } catch (_) {
        // 非 JSON 错误体：保留空 detail，由调用方展示默认错误文案。
      }
      return (bytes: null, source: '', error: detail);
    }
    // HTTP header names are case insensitive, including through local proxies.
    final headers = response.headers.map((key, value) => MapEntry(key.toLowerCase(), value));
    return (bytes: response.bodyBytes, source: headers['x-camera-source'] ?? 'board',
        error: headers['x-board-error'] ?? '');
  }

  /// 抓拍画面 JPEG 字节。
  Future<Uint8List?> fetchPostureFrameImage(
    String deviceId,
    int frameId,
  ) async {
    final request = http.Request(
      'GET',
      _uri('/app/posture/frames/$frameId/image', {'device_id': deviceId}),
    );
    if (token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    final streamed = await _client
        .send(request)
        .timeout(ApiConfig.requestTimeout);
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode != 200) return null;
    return response.bodyBytes;
  }

  Future<ReminderSummary> loadReminder(String deviceId) async {
    final decoded = await _send(
      'GET',
      '/app/reminders',
      query: {'device_id': deviceId, 'tz_offset_minutes': '$_tzOffset'},
    );
    return ReminderSummary.fromApiJson(decoded as Map<String, dynamic>);
  }

  Future<VoiceLibrary> loadVoices(String deviceId) async {
    final decoded = await _send(
      'GET',
      '/app/voices',
      query: {'device_id': deviceId},
    );
    return VoiceLibrary.fromApiJson(decoded as Map<String, dynamic>);
  }

  Future<VoiceClip> addVoice(String deviceId, VoiceDraft draft) async {
    final decoded = await _send(
      'POST',
      '/app/voices',
      body: {
        'device_id': deviceId,
        'scene': draft.scene.name,
        'source': draft.source.name,
        'text': draft.text,
        'clip_name': draft.clipName,
        'duration_seconds': draft.durationSeconds,
      },
    );
    return VoiceClip.fromApiJson(decoded as Map<String, dynamic>);
  }

  /// 上传录音（multipart），后端落盘并自动选中。
  Future<VoiceClip> uploadVoice(
    String deviceId,
    VoiceScene scene,
    Uint8List wav, {
    String name = '',
    double durationSeconds = 0,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$_baseUrl/app/voices/upload'),
    );
    if (token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.fields['device_id'] = deviceId;
    request.fields['scene'] = scene.name;
    request.fields['clip_name'] = name;
    request.fields['source'] = 'recording';
    request.fields['duration_seconds'] = durationSeconds.toStringAsFixed(2);
    request.files.add(
      http.MultipartFile.fromBytes('file', wav, filename: 'voice.wav'),
    );
    final streamed = await request.send().timeout(ApiConfig.requestTimeout);
    final response = await http.Response.fromStream(streamed);
    final bodyText = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AppApiException(
        '上传语音失败（${response.statusCode}）',
        statusCode: response.statusCode,
      );
    }
    return VoiceClip.fromApiJson(jsonDecode(bodyText) as Map<String, dynamic>);
  }

  /// 下载某条语音的 WAV 用于试听；没有音频返回 null。
  /// 修改语音显示名（录音/自定义语音）。
  Future<VoiceClip> renameVoice(
    String deviceId,
    String clipId,
    String name,
  ) async {
    final decoded = await _send(
      'PATCH',
      '/app/voices/$clipId',
      body: {'device_id': deviceId, 'name': name},
    );
    return VoiceClip.fromApiJson(decoded as Map<String, dynamic>);
  }

  Future<Uint8List?> fetchVoiceAudio(String deviceId, String clipId) async {
    final request = http.Request(
      'GET',
      _uri('/app/voices/$clipId/audio', {'device_id': deviceId}),
    );
    if (token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    final streamed = await _client
        .send(request)
        .timeout(ApiConfig.requestTimeout);
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode != 200) return null;
    return response.bodyBytes;
  }

  Future<VoiceLibrary> selectVoice(
    String deviceId,
    VoiceScene scene,
    String clipId,
  ) async {
    final decoded = await _send(
      'POST',
      '/app/voices/select',
      body: {'device_id': deviceId, 'scene': scene.name, 'clip_id': clipId},
    );
    return VoiceLibrary.fromApiJson(decoded as Map<String, dynamic>);
  }

  Future<VoiceLibrary> resetVoice(String deviceId, VoiceScene scene) async {
    final decoded = await _send(
      'POST',
      '/app/voices/reset',
      body: {'device_id': deviceId, 'scene': scene.name},
    );
    return VoiceLibrary.fromApiJson(decoded as Map<String, dynamic>);
  }

  Future<VoiceLibrary> deleteVoice(String deviceId, String clipId) async {
    final decoded = await _send(
      'DELETE',
      '/app/voices/$clipId',
      query: {'device_id': deviceId},
    );
    return VoiceLibrary.fromApiJson(decoded as Map<String, dynamic>);
  }

  int get _tzOffset => DateTime.now().timeZoneOffset.inMinutes;
}
