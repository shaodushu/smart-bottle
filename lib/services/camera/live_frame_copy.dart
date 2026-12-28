/// 实时画面文案：区分「独立摄像头」与旧一体板「板载摄像头」。
///
/// 抽成纯函数，方便单测覆盖来源（`X-Camera-Source`）与错误码/后端 detail。
class CameraLiveCopy {
  const CameraLiveCopy._();

  /// 后端 `/app/posture/live` 约定的错误码（其余 detail 视为给人看的说明）。
  static const Set<String> errorCodes = {
    'camera_unavailable',
    'frame_failed',
    'device_unreachable',
    'computer_failed',
  };

  static String _label(bool separateCamera) =>
      separateCamera ? '独立摄像头' : '板载摄像头';

  /// 取帧成功时的提示。
  ///
  /// [source] 为后端 `X-Camera-Source`（局域网直连成功时调用方传 `board` 或空）。
  static String successHint({
    required String source,
    required bool separateCamera,
  }) {
    final label = _label(separateCamera);
    if (source == 'computer') {
      return '调试模式 · $label不可用，已切换到电脑摄像头';
    }
    // 后端明确告知本次画面来自关联的独立摄像头；即使本地关联信息尚未刷新
    // （例如刚在管理端关联），也不能显示成板载摄像头。
    if (source == 'camera') return '独立摄像头已启动';
    return '$label已启动';
  }

  /// 失败提示。
  ///
  /// [error] 可以是后端错误码（`camera_unavailable` / `frame_failed` /
  /// `device_unreachable` / `computer_failed`），也可以是 409 等返回的中文
  /// `detail`（关联摄像头未配置 IP 等），后者原样展示给用户。
  static String errorMessage({
    required String error,
    required bool separateCamera,
  }) {
    final label = _label(separateCamera);
    switch (error) {
      case 'camera_unavailable':
        return separateCamera
            ? '独立摄像头初始化失败，请检查摄像头供电后重启'
            : '板载摄像头初始化失败，请检查排线后重启设备';
      case 'frame_failed':
        return '$label取帧失败，正在重试';
      case 'computer_failed':
        return '$label不可用，电脑摄像头启动失败';
      case 'device_unreachable':
      case '':
        return separateCamera
            ? '无法连接独立摄像头，请检查摄像头网络或点「地址」重扫'
            : '无法连接摄像头，请检查设备网络或点「地址」重扫';
      default:
        // 409 等后端中文 detail 直接展示；其它未知错误也原样呈现，方便排查。
        return error;
    }
  }
}
