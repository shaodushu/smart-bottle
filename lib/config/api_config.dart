import 'dart:async';
import 'dart:io';

/// 真实 API 的接入点。
///
/// 服务端地址通过 `--dart-define=API_HOST=... --dart-define=API_PORT=...`
/// 指定。真实公网 IP 不写进源码，只在 docs/ 的材料原文中。
///
/// 局域网版可额外传 `--dart-define=API_HOSTS=<h1>,<h2>,...`：App 启动时探测
/// 哪个地址的 `/healthz` 可达（用于电脑在「家里 WiFi / 手机热点」之间切换），
/// 请求连接失败时也会重新探测一次再重试。
class ApiConfig {
  const ApiConfig._();

  static const String scheme = String.fromEnvironment(
    'API_SCHEME',
    defaultValue: 'http',
  );

  static const String host = String.fromEnvironment(
    'API_HOST',
    defaultValue: '127.0.0.1',
  );

  static const int port = int.fromEnvironment('API_PORT', defaultValue: 8080);

  static const String mqttWsOverride = String.fromEnvironment('MQTT_WS_URL');

  /// 逗号分隔的候选服务器地址；为空时只用 [host]。
  static const String _hostsEnv = String.fromEnvironment('API_HOSTS');

  static List<String> get candidateHosts {
    final raw = _hostsEnv.trim();
    if (raw.isEmpty) return [host];
    final list = raw
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
    return list.isEmpty ? [host] : list;
  }

  static bool get lanEnabled => _hostsEnv.trim().isNotEmpty;
  static final _changes = StreamController<String>.broadcast();
  static Stream<String> get hostChanges => _changes.stream;

  // LAN builds follow the selected API host even for cached login credentials.
  static String realtimeUrl(String supplied) {
    if (!lanEnabled) return supplied;
    final uri = Uri.tryParse(mqttWsOverride.isEmpty ? supplied : mqttWsOverride);
    if (uri == null || !uri.hasAuthority) return mqttWsUrl;
    return uri.replace(host: activeHost).toString();
  }

  static bool get hasMultipleHosts => candidateHosts.length > 1;

  static String _activeHost = host;
  static bool _probed = false;

  static String get activeHost => _activeHost;

  /// 探测候选地址，选一个能连上的作为当前主机；返回主机是否发生变化。
  ///
  /// [deep] 为 true 且候选地址都不通时，会用本机 WiFi IP 推断 /24 网段扫描
  /// 8080 端口的 `/healthz`（电脑在热点/家里 WiFi 下 IP 变了也能自动找到）。
  static Future<bool> resolveHost({
    bool force = false,
    bool deep = false,
  }) async {
    // 只有编译时传了 API_HOSTS 才探测/扫网段（云端单地址包不受影响）。
    if (_hostsEnv.trim().isEmpty) return false;
    if (!force && _probed) return false;
    final hosts = candidateHosts;
    String? found;
    if (hosts.length > 1) {
      found = await _probeHosts(
        hosts,
        connectTimeoutMs: 900,
        readTimeoutMs: 1600,
      );
    } else if (hosts.length == 1 && _hostsEnv.trim().isNotEmpty) {
      found = await _probeHosts(
        hosts,
        connectTimeoutMs: 900,
        readTimeoutMs: 1600,
      );
    }
    if (found == null && deep) {
      found = await _sweepLocalSubnet();
    }
    _probed = true;
    final previous = _activeHost;
    if (found != null) _activeHost = found;
    if (_activeHost != previous) _changes.add(_activeHost);
    return _activeHost != previous;
  }

  /// 并发探测一批主机，返回第一个 `/healthz` 返回 200 的地址。
  static Future<String?> _probeHosts(
    List<String> hosts, {
    required int connectTimeoutMs,
    required int readTimeoutMs,
  }) async {
    String? found;
    await Future.wait(
      hosts.map((candidate) async {
        if (found != null) return;
        try {
          final client = HttpClient()
            ..connectionTimeout = Duration(milliseconds: connectTimeoutMs);
          final request = await client.getUrl(
            Uri.parse('$scheme://$candidate:$port/healthz'),
          );
          final response = await request.close().timeout(
            Duration(milliseconds: readTimeoutMs),
          );
          await response.drain<void>();
          client.close(force: true);
          if (response.statusCode == 200) found ??= candidate;
        } catch (_) {
          // 不可达，继续试下一个。
        }
      }),
    );
    return found;
  }

  /// 扫描本机所在 /24 网段，找跑着本后端的电脑（IP 变了也能自动切）。
  static Future<String?> _sweepLocalSubnet() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final targets = <String>[];
      for (final ni in interfaces) {
        for (final addr in ni.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
          final parts = ip.split('.');
          if (parts.length != 4) continue;
          final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
          for (var i = 1; i <= 254; i++) {
            final candidate = '$prefix.$i';
            if (!targets.contains(candidate)) targets.add(candidate);
          }
        }
      }
      for (var i = 0; i < targets.length; i += 48) {
        final end = i + 48 > targets.length ? targets.length : i + 48;
        final found = await _probeHosts(
          targets.sublist(i, end),
          connectTimeoutMs: 260,
          readTimeoutMs: 650,
        );
        if (found != null) return found;
      }
    } catch (_) {
      // 拿不到网卡信息/扫描失败：保持现有地址。
    }
    return null;
  }

  /// 开发便利：直接指定已绑定设备，跳过设备选择。
  static const String presetDeviceId = String.fromEnvironment('API_DEVICE_ID');

  /// 开发便利：自动绑定 `API_DEVICE_ID` 时使用的绑定码。
  static const String bindCode = String.fromEnvironment('API_BIND_CODE');

  static String get apiBaseUrl => '$scheme://$_activeHost:$port/api/v1';

  /// Device-facing backend origin (without `/api/v1`), e.g. for NVS `api_base`.
  static String get serverBaseUrl => '$scheme://$_activeHost:$port';

  static String get mqttWsUrl {
    if (mqttWsOverride.isNotEmpty) {
      if (lanEnabled) {
        final uri = Uri.tryParse(mqttWsOverride);
        if (uri != null) return uri.replace(host: _activeHost).toString();
      }
      return mqttWsOverride;
    }
    final wsScheme = scheme == 'https' ? 'wss' : 'ws';
    return '$wsScheme://$_activeHost:$port/mqtt';
  }

  static const Duration requestTimeout = Duration(seconds: 15);

  static String get authLogin => '$apiBaseUrl/app/auth/login';
  static String get authRegister => '$apiBaseUrl/app/auth/register';
  static String get authLogout => '$apiBaseUrl/app/auth/logout';
  static String get authEmailCode => '$apiBaseUrl/app/auth/email-code';
  static String get authMe => '$apiBaseUrl/app/auth/me';
  static String device(String id) => '$apiBaseUrl/app/devices/$id';
  static String get devices => '$apiBaseUrl/app/devices';
  static String get deviceBind => '$apiBaseUrl/app/devices/bind';
  static String get bootstrap => '$apiBaseUrl/app/bootstrap';
  static String get settings => '$apiBaseUrl/app/settings';
  static String get drinkDays => '$apiBaseUrl/app/drink/days';
  static String get water => '$apiBaseUrl/app/water';
  static String get waterMeasure => '$apiBaseUrl/app/water/measure';
  static String get posture => '$apiBaseUrl/app/posture';
  static String get postureCheck => '$apiBaseUrl/app/posture/check';
  static String get reminders => '$apiBaseUrl/app/reminders';
  static String get voices => '$apiBaseUrl/app/voices';
  static String get voiceSelect => '$apiBaseUrl/app/voices/select';
  static String get voiceReset => '$apiBaseUrl/app/voices/reset';
  static String voiceById(String id) => '$apiBaseUrl/app/voices/$id';
}
