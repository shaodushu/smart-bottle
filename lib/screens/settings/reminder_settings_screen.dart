import 'package:flutter/cupertino.dart';

import '../../widgets/app_scaffold.dart';
import '../../widgets/reminder_settings_section.dart';

/// 提醒设置二级页：开关、节奏与语音库都收在这里，避免“我的”首屏过长。
class ReminderSettingsScreen extends StatelessWidget {
  const ReminderSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppPageScaffold(
      title: '提醒',
      children: [ReminderSettingsSection()],
    );
  }
}
