import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

/// 试听：既支持内存里的录音字节，也支持后端下载回来的预设音频。
class VoicePlayer {
  final AudioPlayer _player = AudioPlayer();
  File? _tempFile;

  /// 播放完成时触发（用于把“播放中”按钮恢复成“试听”）。
  Stream<void> get onComplete => _player.onPlayerComplete;

  Future<void> playBytes(Uint8List data) async {
    await _player.stop();
    await _cleanupTemp();
    // iOS 的 audioplayers 不支持 BytesSource（setSourceBytes 未实现）：
    // 统一写到临时文件再用文件源播放，Windows/Android/iOS 行为一致。
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'sb_preview_${DateTime.now().millisecondsSinceEpoch}.wav',
    );
    await file.writeAsBytes(data, flush: true);
    _tempFile = file;
    await _player.play(DeviceFileSource(file.path));
  }

  Future<void> stop() => _player.stop();

  Future<void> dispose() async {
    await _cleanupTemp();
    await _player.dispose();
  }

  Future<void> _cleanupTemp() async {
    final file = _tempFile;
    _tempFile = null;
    if (file == null) return;
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // ignore cleanup failure
    }
  }
}
