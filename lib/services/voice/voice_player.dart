import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

/// 试听：既支持内存里的录音字节，也支持后端下载回来的预设音频。
class VoicePlayer {
  final AudioPlayer _player = AudioPlayer();

  /// 播放完成时触发（用于把“播放中”按钮恢复成“试听”）。
  Stream<void> get onComplete => _player.onPlayerComplete;

  Future<void> playBytes(Uint8List data) async {
    await _player.stop();
    await _player.play(BytesSource(data));
  }

  Future<void> stop() => _player.stop();

  Future<void> dispose() => _player.dispose();
}
