import 'dart:io';
import 'dart:typed_data';

import 'package:record/record.dart';

/// 录音：16 kHz / 单声道 / 16-bit PCM WAV，直接与板子和后端格式对齐。
class VoiceRecorder {
  VoiceRecorder();

  final AudioRecorder _recorder = AudioRecorder();
  String? _path;

  bool get isRecording => _path != null;

  Future<bool> ensurePermission() async {
    try {
      final has = await _recorder.hasPermission();
      if (has) return true;
    } catch (_) {
      // fall through
    }
    try {
      return await _recorder.hasPermission();
    } catch (_) {
      return false;
    }
  }

  Future<bool> start() async {
    final permitted = await ensurePermission();
    if (!permitted) return false;
    final path =
        '${Directory.systemTemp.path}${Platform.pathSeparator}sb_rec_${DateTime.now().millisecondsSinceEpoch}.wav';
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
        bitRate: 256000,
      ),
      path: path,
    );
    _path = path;
    return true;
  }

  /// 停止录音并返回 WAV 字节；失败返回 null。
  Future<Uint8List?> stop() async {
    String? path;
    try {
      path = await _recorder.stop();
    } catch (_) {
      path = _path;
    }
    final target = path ?? _path;
    _path = null;
    if (target == null) return null;
    final file = File(target);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    try {
      await file.delete();
    } catch (_) {
      // ignore cleanup failure
    }
    return bytes;
  }

  Future<void> dispose() => _recorder.dispose();
}
