import 'device.dart';
import 'voice.dart';
import 'water.dart';

sealed class WaterMeasureState {
  const WaterMeasureState();

  bool get isBusy => this is WaterMeasureMeasuring;
}

class WaterMeasureIdle extends WaterMeasureState {
  const WaterMeasureIdle();
}

class WaterMeasureMeasuring extends WaterMeasureState {
  const WaterMeasureMeasuring({
    required this.secondsLeft,
    required this.progress,
  });

  final int secondsLeft;
  final double progress;
}

class WaterMeasureSuccess extends WaterMeasureState {
  const WaterMeasureSuccess(this.reading);

  final WaterReading reading;
}

class WaterMeasureTimeout extends WaterMeasureState {
  const WaterMeasureTimeout();
}

/// TDS 探头不在水里：暂未开启检测，不测、不记录，页面保留最近一次数据。
class WaterMeasureNotReady extends WaterMeasureState {
  const WaterMeasureNotReady();
}

class WaterMeasureInvalid extends WaterMeasureState {
  const WaterMeasureInvalid();
}

class WaterMeasureOffline extends WaterMeasureState {
  const WaterMeasureOffline();
}

enum ProvisioningFailureReason {
  wrongPassword,
  timeout,
  unsupportedBand,
  apNotFound;

  String get defaultMessage {
    switch (this) {
      case ProvisioningFailureReason.wrongPassword:
        return 'Wi-Fi 密码不对，检查后再试一次。';
      case ProvisioningFailureReason.timeout:
        return '设备没有响应，靠近一点，确认指示灯在慢闪。';
      case ProvisioningFailureReason.unsupportedBand:
        return '只支持 2.4G Wi-Fi，5G 那一路连不上。';
      case ProvisioningFailureReason.apNotFound:
        return '没找到设备热点，先让设备重新进入配网。';
    }
  }
}

sealed class ProvisioningState {
  const ProvisioningState();
}

class ProvisioningIdle extends ProvisioningState {
  const ProvisioningIdle();
}

class ProvisioningConnecting extends ProvisioningState {
  const ProvisioningConnecting();
}

class ProvisioningSuccess extends ProvisioningState {
  const ProvisioningSuccess(this.device);

  final Device device;
}

class ProvisioningFailure extends ProvisioningState {
  const ProvisioningFailure({required this.reason, String? message})
    : message = message ?? '';

  final ProvisioningFailureReason reason;
  final String message;

  String get displayMessage =>
      message.isNotEmpty ? message : reason.defaultMessage;
}

sealed class VoiceSaveState {
  const VoiceSaveState();

  bool get isBusy => this is VoiceSaveChecking;
}

class VoiceSaveIdle extends VoiceSaveState {
  const VoiceSaveIdle();
}

class VoiceSaveChecking extends VoiceSaveState {
  const VoiceSaveChecking();
}

class VoiceSaveFailed extends VoiceSaveState {
  const VoiceSaveFailed(this.message);

  final String message;
}

class VoiceSaveSuccess extends VoiceSaveState {
  const VoiceSaveSuccess(this.clip);

  final VoiceClip clip;
}
