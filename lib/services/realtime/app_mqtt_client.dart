import 'dart:async';
import 'dart:convert';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import '../../config/api_config.dart';
import '../../models/auth.dart';
import '../../models/remote_state.dart';

/// App 侧 MQTT：用账号级凭证订阅 `{topicPrefix}/{deviceId}/state`。
///
/// topic 前缀与账号绑定（`smartbottle/v1/app/u/<user_id>`），
/// broker 端按 dynsec ACL 只放行本人的前缀。
class AppMqttClient {
  AppMqttClient({required this.deviceId, required MqttCredentials credentials})
    : _url = ApiConfig.realtimeUrl(credentials.url),
      _username = credentials.username,
      _password = credentials.password,
      _topicPrefix = credentials.topicPrefix;

  final String deviceId;
  String get url => _url;
  final String _url;
  final String _username;
  final String _password;
  final String _topicPrefix;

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

  String get topicPrefix => _topicPrefix;

  String get _stateTopic => '$_topicPrefix/$deviceId/state';

  Uri get _uri {
    final parsed = Uri.tryParse(_url);
    if (parsed == null || !parsed.hasScheme || parsed.host.isEmpty) {
      throw StateError('MQTT URL 不合法：$_url');
    }
    return parsed;
  }

  String get _clientId =>
      'sb-app-${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}';

  Future<void> connect() async {
    if (_disposed || _connecting || _client != null) return;
    _stopped = false;
    if (_username.isEmpty || _password.isEmpty || _topicPrefix.isEmpty) {
      // 未拿到账号凭证时保持静默，REST 轮询兜底。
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
    client.subscribe(_stateTopic, MqttQos.atLeastOnce);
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
    if (message.topic != _stateTopic) return;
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
