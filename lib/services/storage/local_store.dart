import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/app_settings.dart';
import '../../models/auth.dart';
import '../../models/device.dart';
import '../../models/voice.dart';

class LocalStore {
  LocalStore(this._prefs);

  final SharedPreferences _prefs;

  static const settingsKey = 'sb.settings.v1';
  static const voicesKey = 'sb.voices.v1';
  static const deviceKey = 'sb.device.v1';
  static const authKey = 'sb.auth.v1';
  static const cameraHostKey = 'sb.camera_host.v1';

  AppSettings loadSettings() {
    final raw = _prefs.getString(settingsKey);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppSettings.fromJson(decoded);
      }
    } catch (_) {
      // 损坏的 JSON 回退默认值，不让启动失败。
    }
    return const AppSettings();
  }

  Future<bool> saveSettings(AppSettings settings) =>
      _prefs.setString(settingsKey, jsonEncode(settings.toJson()));

  VoiceLibrary loadVoices() {
    final raw = _prefs.getString(voicesKey);
    if (raw == null || raw.isEmpty) return VoiceLibrary.empty;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final library = VoiceLibrary.fromJson(decoded);
        if (library.clips.isEmpty) return VoiceLibrary.empty;
        return library;
      }
    } catch (_) {
      // 损坏的 JSON 回退默认值。
    }
    return VoiceLibrary.empty;
  }

  Future<bool> saveVoices(VoiceLibrary library) =>
      _prefs.setString(voicesKey, jsonEncode(library.toJson()));

  Device? loadDevice() {
    final raw = _prefs.getString(deviceKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return Device.fromJson(decoded);
    } catch (_) {
      // 损坏的 JSON 回退 null。
    }
    return null;
  }

  Future<bool> saveDevice(Device device) =>
      _prefs.setString(deviceKey, jsonEncode(device.toJson()));

  Future<bool> clearDevice() async {
    await _prefs.remove(cameraHostKey);
    return _prefs.remove(deviceKey);
  }

  String? loadCameraHost() {
    final raw = _prefs.getString(cameraHostKey)?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  Future<bool> saveCameraHost(String host) {
    final trimmed = host.trim();
    if (trimmed.isEmpty) return _prefs.remove(cameraHostKey);
    return _prefs.setString(cameraHostKey, trimmed);
  }

  Future<bool> clearCameraHost() => _prefs.remove(cameraHostKey);

  AuthSession? loadAuth() {
    final raw = _prefs.getString(authKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final session = AuthSession.fromJson(decoded);
        if (session.token.isEmpty) return null;
        final expiresAt = session.expiresAt;
        if (expiresAt != null && expiresAt.isBefore(DateTime.now())) {
          return null;
        }
        return session;
      }
    } catch (_) {
      // 损坏的 JSON 视为未登录。
    }
    return null;
  }

  Future<bool> saveAuth(AuthSession session) =>
      _prefs.setString(authKey, jsonEncode(session.toJson()));

  /// 退出登录/切换账号时清掉与账号绑定的本地数据，避免串号。
  Future<void> clearUserData() async {
    await _prefs.remove(authKey);
    await _prefs.remove(deviceKey);
    await _prefs.remove(cameraHostKey);
    await _prefs.remove(settingsKey);
    await _prefs.remove(voicesKey);
  }

  Future<void> clearAll() async {
    await clearUserData();
  }
}
