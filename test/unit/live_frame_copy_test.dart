import 'package:flutter_test/flutter_test.dart';
import 'package:smart_bottle/services/camera/live_frame_copy.dart';

void main() {
  group('CameraLiveCopy.successHint', () {
    test('source=camera always reports the separate camera', () {
      expect(
        CameraLiveCopy.successHint(source: 'camera', separateCamera: true),
        '独立摄像头已启动',
      );
      // 后端说来自独立摄像头时，即使本地关联信息尚未刷新也不能显示板载。
      expect(
        CameraLiveCopy.successHint(source: 'camera', separateCamera: false),
        '独立摄像头已启动',
      );
      expect(
        CameraLiveCopy.successHint(source: 'camera', separateCamera: false),
        isNot(contains('板载')),
      );
    });

    test('board/LAN source follows the device type', () {
      expect(
        CameraLiveCopy.successHint(source: 'board', separateCamera: false),
        '板载摄像头已启动',
      );
      // 局域网直连成功时 source 默认 board；关联了独立摄像头不能说成板载。
      expect(
        CameraLiveCopy.successHint(source: 'board', separateCamera: true),
        '独立摄像头已启动',
      );
      expect(
        CameraLiveCopy.successHint(source: '', separateCamera: true),
        '独立摄像头已启动',
      );
    });

    test('computer fallback keeps the debug hint and adjusts the label', () {
      expect(
        CameraLiveCopy.successHint(source: 'computer', separateCamera: false),
        '调试模式 · 板载摄像头不可用，已切换到电脑摄像头',
      );
      expect(
        CameraLiveCopy.successHint(source: 'computer', separateCamera: true),
        '调试模式 · 独立摄像头不可用，已切换到电脑摄像头',
      );
    });
  });

  group('CameraLiveCopy.errorMessage', () {
    test('camera_unavailable/frame_failed distinguish separate vs board', () {
      expect(
        CameraLiveCopy.errorMessage(
          error: 'camera_unavailable',
          separateCamera: true,
        ),
        '独立摄像头初始化失败，请检查摄像头供电后重启',
      );
      expect(
        CameraLiveCopy.errorMessage(
          error: 'camera_unavailable',
          separateCamera: false,
        ),
        '板载摄像头初始化失败，请检查排线后重启设备',
      );
      expect(
        CameraLiveCopy.errorMessage(
          error: 'frame_failed',
          separateCamera: true,
        ),
        '独立摄像头取帧失败，正在重试',
      );
      expect(
        CameraLiveCopy.errorMessage(
          error: 'frame_failed',
          separateCamera: false,
        ),
        '板载摄像头取帧失败，正在重试',
      );
      expect(
        CameraLiveCopy.errorMessage(
          error: 'camera_unavailable',
          separateCamera: true,
        ),
        isNot(contains('板载')),
      );
    });

    test('unreachable, debug fallback and backend detail', () {
      expect(
        CameraLiveCopy.errorMessage(
          error: 'device_unreachable',
          separateCamera: true,
        ),
        '无法连接独立摄像头，请检查摄像头网络或点「地址」重扫',
      );
      expect(
        CameraLiveCopy.errorMessage(
          error: 'device_unreachable',
          separateCamera: false,
        ),
        '无法连接摄像头，请检查设备网络或点「地址」重扫',
      );
      expect(
        CameraLiveCopy.errorMessage(error: '', separateCamera: true),
        '无法连接独立摄像头，请检查摄像头网络或点「地址」重扫',
      );
      expect(
        CameraLiveCopy.errorMessage(
          error: 'computer_failed',
          separateCamera: true,
        ),
        '独立摄像头不可用，电脑摄像头启动失败',
      );
      expect(
        CameraLiveCopy.errorMessage(
          error: 'computer_failed',
          separateCamera: false,
        ),
        '板载摄像头不可用，电脑摄像头启动失败',
      );
      // 409 等后端中文 detail 原样展示。
      expect(
        CameraLiveCopy.errorMessage(
          error: '关联摄像头尚未上报 IP，请稍后重试',
          separateCamera: true,
        ),
        '关联摄像头尚未上报 IP，请稍后重试',
      );
    });
  });
}
