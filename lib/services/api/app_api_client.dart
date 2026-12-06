import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../config/api_config.dart';
import '../../models/app_settings.dart';
import '../../models/app_snapshot.dart';
import '../../models/device.dart';
import '../../models/device_option.dart';
import '../../models/drink.dart';
import '../../models/posture.dart';
import '../../models/reminder.dart';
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
  AppApiClient({http.Client? client, String? baseUrl, String? token})
    : _client = client ?? http.Client(),
      _baseUrl = baseUrl ?? ApiConfig.apiBaseUrl,
      _token = token ?? ApiConfig.apiToken;

  final http.Client _client;
  final String _baseUrl;
  final String _token;

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (_token.isNotEmpty) 'Authorization': 'Bearer $_token',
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
    final request = http.Request(method, _uri(path, query));
    request.headers.addAll(_headers);
    if (body != null) request.body = jsonEncode(body);
    final streamed = await _client
        .send(request)
        .timeout(ApiConfig.requestTimeout);
    final response = await http.Response.fromStream(streamed);
    final bodyText = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode < 200 || response.statusCode >= 300) {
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
        if (tzOffsetMinutes != null)
          'tz_offset_minutes': '$tzOffsetMinutes',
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

  Future<List<DrinkDay>> loadDrinkDays(
    String deviceId, {
    int count = 7,
  }) async {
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

  Future<PostureDay> loadPosture(String deviceId) async {
    final decoded = await _send(
      'GET',
      '/app/posture',
      query: {
        'device_id': deviceId,
        'tz_offset_minutes': '$_tzOffset',
      },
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

  Future<ReminderSummary> loadReminder(String deviceId) async {
    final decoded = await _send(
      'GET',
      '/app/reminders',
      query: {
        'device_id': deviceId,
        'tz_offset_minutes': '$_tzOffset',
      },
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
