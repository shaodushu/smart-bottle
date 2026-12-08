import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../router/route_paths.dart';

/// 验证码 60 秒重发倒计时，注册/找回密码共用。
mixin EmailCodeCountdown<T extends StatefulWidget>
    on State<T> {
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

String? validatePassword(String value) {
  if (value.length < 8) return '密码至少 8 位';
  if (value.length > 128) return '密码最长 128 位';
  return null;
}

void goLogin(BuildContext context) => context.go(RoutePaths.login);
