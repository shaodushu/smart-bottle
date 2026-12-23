import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../router/route_paths.dart';

/// 验证码 60 秒重发倒计时。
mixin EmailCodeCountdown<T extends StatefulWidget> on State<T> {
  Timer? _codeTimer;
  int _secondsLeft = 0;

  int get codeSecondsLeft => _secondsLeft;
  bool get codeSending => _secondsLeft > 0;

  void startCodeCountdown(int seconds) {
    _codeTimer?.cancel();
    setState(() => _secondsLeft = seconds);
    _codeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() => _secondsLeft = 0);
      } else {
        setState(() => _secondsLeft -= 1);
      }
    });
  }

  @override
  void dispose() {
    _codeTimer?.cancel();
    super.dispose();
  }
}

/// 简单的邮箱格式校验，和后端保持一致（不做完整 RFC）。
String? validateEmail(String value) {
  final email = value.trim();
  if (email.isEmpty) return '请填写邮箱';
  final match = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);
  if (!match) return '邮箱格式不正确';
  return null;
}

/// 登录页地址；带上 [next] 后，登录成功会回到该页面（如添加设备）。
String loginLocation({String? next}) {
  final hasNext = next != null && next.isNotEmpty;
  return Uri(
    path: RoutePaths.login,
    queryParameters: hasNext ? {'next': next} : null,
  ).toString();
}

/// 主动打开发登录页（可返回上一页），用于游客点击需要账号的入口。
void openLogin(BuildContext context, {String? next}) {
  context.push(loginLocation(next: next));
}

/// 需要登录的操作入口：已登录直接执行，未登录先去登录并在成功后回到目标页。
void requireLoginOr(
  BuildContext context, {
  required bool loggedIn,
  required String next,
  required VoidCallback onLoggedIn,
}) {
  if (loggedIn) {
    onLoggedIn();
  } else {
    openLogin(context, next: next);
  }
}
