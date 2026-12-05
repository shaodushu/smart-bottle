import 'package:flutter/foundation.dart';

@immutable
class UserProfile {
  const UserProfile({required this.name});

  final String name;

  static const demo = UserProfile(name: '王鱼');

  String greeting(DateTime now) {
    if (now.hour < 12) return '早上好';
    if (now.hour < 18) return '下午好';
    return '晚上好';
  }
}
