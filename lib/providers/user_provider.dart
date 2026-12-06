import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/user_profile.dart';

class UserNotifier extends StateNotifier<UserProfile> {
  UserNotifier() : super(UserProfile.demo);

  void setUser(UserProfile user) => state = user;
}

final userProvider = StateNotifierProvider<UserNotifier, UserProfile>((ref) {
  return UserNotifier();
});
