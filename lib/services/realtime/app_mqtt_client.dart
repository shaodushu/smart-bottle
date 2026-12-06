import 'dart:async';
import 'dart:convert';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import '../../config/api_config.dart';
import '../../models/remote_state.dart';

/// App 侧 MQTT：只订阅后端发布的 `smartbottle/v1/app/{deviceId}/state`。
class AppMqttClient {
  AppMqttClient({
    required this.deviceId,
    String? url,
    String? username,
    String? password,
  }) : _url = url ?? ApiConfig.mqttWsUrl,
       _username = username ?? ApiConfig.mqttUsername,
       _password = password ?? ApiConfig.mqttPassword;

  final String deviceId;
  final String _url;
  final String _username;
  final String _password;

  final _stateController = StreamController<RemoteState>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();

  MqttServerClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _messageSub;
  Timer? _retryTimer;
  bool _connecting = false;
  bool _disposed = false;
  bool _stopped = false;

  Stream<RemoteState> get states => _stateController.stream;
  Stream<bool> get connection => _connectionController.stream;

  Uri get _uri {
    final parsed = Uri.tryParse(_url);
    if (parsed == null || !parsed.hasScheme || parsed.host.isEmpty) {
      throw StateError('MQTT_WS_URL 不合法：$_url');
    }
    return parsed;
  }

  String get _clientId =>
      'sb-app-${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';

  Future<void> connect() async {
    if (_disposed || _connecting || _client != null) return;
    _stopped = false;
    if (_username.isEmpty || _password.isEmpty) {
      // 未配置 MQTT 凭据时保持静默，REST 轮询兜底。
      return;
    }
    _connecting = true;
    final uri = _uri;
    final defaultPort = uri.scheme == 'wss' ? 443 : 80;
    final port = uri.hasPort ? uri.port : defaultPort;
    final client = MqttServerClient.withPort(_url, _clientId, port);
    client.useWebSocket = true;
    client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
    client.keepAlivePeriod = 20;
    client.autoReconnect = false;
    client.logging(on: false);
    client.connectionTimeout = 10000;
    client.onConnected = _onConnected;
    client.onDisconnected = _onDisconnected;
    _client = client;
    try {
      final status = await client.connect(_username, _password);
      if (status == null ||
          status.returnCode != MqttConnectReturnCode.connectionAccepted) {
        throw StateError('MQTT 连接失败：${status?.returnCode}');
      }
    } catch (_) {
      _client = null;
      if (!_disposed) _scheduleRetry();
    } finally {
      _connecting = false;
    }
  }

  void _scheduleRetry() {
    if (_disposed || _stopped) return;
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 5), () {
      if (!_disposed && !_stopped && _client == null) connect();
    });
  }

  void _onConnected() {
    final client = _client;
    if (client == null) return;
    _messageSub?.cancel();
    _messageSub = client.updates?.listen((messages) {
      for (final message in messages) {
        _onMessage(message);
      }
    });
    client.subscribe(
      '${ApiConfig.mqttAppTopicPrefix}/$deviceId/state',
      MqttQos.atLeastOnce,
    );
    _connectionController.add(true);
  }

  void _onDisconnected() {
    _connectionController.add(false);
    _messageSub?.cancel();
    _messageSub = null;
    _client = null;
    if (!_stopped) _scheduleRetry();
  }

  void _onMessage(MqttReceivedMessage<MqttMessage> message) {
    final expected =
        '${ApiConfig.mqttAppTopicPrefix}/$deviceId/state';
    if (message.topic != expected) return;
    final publish = message.payload;
    if (publish is! MqttPublishMessage) return;
    try {
      final text = utf8.decode(publish.payload.message);
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) {
        _stateController.add(RemoteState.fromJson(decoded));
      }
    } catch (_) {
      // 忽略坏消息，等待下一次 state。
    }
  }

  Future<void> disconnect() async {
    _stopped = true;
    _retryTimer?.cancel();
    await _messageSub?.cancel();
    _messageSub = null;
    final client = _client;
    _client = null;
    _connectionController.add(false);
    if (client != null) {
      try {
        client.disconnect();
      } catch (_) {
        // ignore
      }
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await disconnect();
    await _stateController.close();
    await _connectionController.close();
  }
}
