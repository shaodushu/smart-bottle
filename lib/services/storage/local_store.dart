import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/app_settings.dart';
import '../../models/device.dart';
import '../../models/voice.dart';

class LocalStore {
  LocalStore(this._prefs);

  final SharedPreferences _prefs;

  static const settingsKey = 'sb.settings.v1';
  static const voicesKey = 'sb.voices.v1';
  static const deviceKey = 'sb.device.v1';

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
    if (raw == null || raw.isEmpty) return VoiceLibrary.defaults();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final library = VoiceLibrary.fromJson(decoded);
        if (library.clips.isEmpty) return VoiceLibrary.defaults();
        return library;
      }
    } catch (_) {
      // 损坏的 JSON 回退默认值。
    }
    return VoiceLibrary.defaults();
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

  Future<bool> clearDevice() => _prefs.remove(deviceKey);

  Future<void> clearAll() async {
    await _prefs.remove(settingsKey);
    await _prefs.remove(voicesKey);
    await _prefs.remove(deviceKey);
  }
}
