import 'package:flutter/foundation.dart';

/// App 账号信息，对应后端 `/api/v1/app/auth` 的 `user`。
@immutable
class AuthUser {
  const AuthUser({
    required this.id,
    required this.email,
    required this.displayName,
    this.avatar = '',
  });

  final String id;
  final String email;

  /// 后端随机分配的昵称，App 不提供编辑入口。
  final String displayName;

  /// 后端随机分配的 emoji 头像。
  final String avatar;

  String get label => displayName.isEmpty ? email : displayName;

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      id: json['id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      displayName: json['display_name'] as String? ?? '',
      avatar: json['avatar'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'display_name': displayName,
    'avatar': avatar,
  };
}

/// 后端为每个账号签发的 MQTT 凭证；只能订阅 `topicPrefix/<deviceId>/state`。
@immutable
class MqttCredentials {
  const MqttCredentials({
    required this.url,
    required this.username,
    required this.password,
    required this.topicPrefix,
  });

  final String url;
  final String username;
  final String password;
  final String topicPrefix;

  factory MqttCredentials.fromJson(Map<String, dynamic> json) {
    return MqttCredentials(
      url: json['url'] as String? ?? '',
      username: json['username'] as String? ?? '',
      password: json['password'] as String? ?? '',
      topicPrefix: json['topic_prefix'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'url': url,
    'username': username,
    'password': password,
    'topic_prefix': topicPrefix,
  };

  bool get isUsable =>
      url.isNotEmpty && username.isNotEmpty && password.isNotEmpty;
}

/// 一次登录会话：Bearer token + 用户 + MQTT 凭证。
@immutable
class AuthSession {
  const AuthSession({
    required this.token,
    this.expiresAt,
    required this.user,
    this.mqtt,
    this.isNewUser = false,
  });

  final String token;
  final DateTime? expiresAt;
  final AuthUser user;
  final MqttCredentials? mqtt;

  /// 本次验证码登录是否刚创建了账号（后端 `is_new_user`）。
  final bool isNewUser;

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final rawUser = json['user'];
    final rawMqtt = json['mqtt'];
    return AuthSession(
      token: json['token'] as String? ?? '',
      expiresAt: DateTime.tryParse(json['expires_at'] as String? ?? ''),
      user: rawUser is Map<String, dynamic>
          ? AuthUser.fromJson(rawUser)
          : const AuthUser(id: '', email: '', displayName: ''),
      mqtt: rawMqtt is Map<String, dynamic>
          ? MqttCredentials.fromJson(rawMqtt)
          : null,
      isNewUser: json['is_new_user'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'token': token,
    'expires_at': expiresAt?.toIso8601String(),
    'user': user.toJson(),
    'mqtt': mqtt?.toJson(),
    'is_new_user': isNewUser,
  };

  AuthSession copyWith({AuthUser? user, MqttCredentials? mqtt}) {
    return AuthSession(
      token: token,
      expiresAt: expiresAt,
      user: user ?? this.user,
      mqtt: mqtt ?? this.mqtt,
      isNewUser: isNewUser,
    );
  }
}
