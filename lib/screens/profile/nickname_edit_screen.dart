import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth_provider.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_toast.dart';
import '../auth/auth_widgets.dart';

/// 昵称编辑二级页：个人资料只保留入口，不再内嵌输入框。
class NicknameEditScreen extends ConsumerStatefulWidget {
  const NicknameEditScreen({super.key});

  @override
  ConsumerState<NicknameEditScreen> createState() => _NicknameEditScreenState();
}

class _NicknameEditScreenState extends ConsumerState<NicknameEditScreen> {
  late final TextEditingController _controller;
  late final FocusNode _focus;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: ref.read(authProvider).user?.displayName ?? '',
    );
    _focus = FocusNode()..addListener(_syncFocus);
  }

  void _syncFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppPageScaffold(
      title: '昵称',
      children: [
        Text('这个名字会显示在首页问候里。', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        AuthGroupCard(
          focused: _focus.hasFocus,
          child: AuthFieldRow(
            controller: _controller,
            focusNode: _focus,
            icon: CupertinoIcons.person,
            hint: '显示名称',
            focused: _focus.hasFocus,
            enabled: !_saving,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
          ),
        ),
        const SizedBox(height: 12),
        AppButton(
          label: _saving ? '保存中…' : '保存',
          loading: _saving,
          expand: true,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }

  Future<void> _save() async {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      showAppToast(context, '昵称不能为空');
      return;
    }
    setState(() => _saving = true);
    final error = await ref.read(authProvider.notifier).updateProfile(name);
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      showAppToast(context, error);
      return;
    }
    showAppToast(context, '昵称已更新', tone: AppToastTone.success);
    Navigator.of(context).maybePop();
  }
}
