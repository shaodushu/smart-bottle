import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../providers/device_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_list.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../auth/auth_common.dart';
import '../auth/auth_widgets.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  late final TextEditingController _displayName;
  late final TextEditingController _oldPassword;
  late final TextEditingController _newPassword;
  late final TextEditingController _confirmPassword;
  late final FocusNode _nameFocus;
  late final FocusNode _oldFocus;
  late final FocusNode _newFocus;
  late final FocusNode _confirmFocus;
  bool _savingName = false;
  bool _savingPassword = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    final user = ref.read(authProvider).user;
    _displayName = TextEditingController(text: user?.displayName ?? '');
    _oldPassword = TextEditingController();
    _newPassword = TextEditingController();
    _confirmPassword = TextEditingController();
    _nameFocus = FocusNode()..addListener(_syncFocus);
    _oldFocus = FocusNode()..addListener(_syncFocus);
    _newFocus = FocusNode()..addListener(_syncFocus);
    _confirmFocus = FocusNode()..addListener(_syncFocus);
  }

  void _syncFocus() {
    if (mounted) setState(() {});
  }

  bool get _passwordGroupFocused =>
      _oldFocus.hasFocus || _newFocus.hasFocus || _confirmFocus.hasFocus;

  @override
  void dispose() {
    _displayName.dispose();
    _oldPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    _nameFocus.dispose();
    _oldFocus.dispose();
    _newFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final auth = ref.watch(authProvider);
    final user = auth.user;

    return PageScaffold(
      title: '个人资料',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          AppCard(
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tokens.accentSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    _initial(user?.label ?? '?'),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: tokens.accent,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.label ?? '未登录',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        user?.email ?? '',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const AppSectionLabel('昵称'),
          AuthGroupCard(
            focused: _nameFocus.hasFocus,
            child: AuthFieldRow(
              controller: _displayName,
              focusNode: _nameFocus,
              icon: Icons.person_outline_rounded,
              hint: '显示名称',
              focused: _nameFocus.hasFocus,
              enabled: !_savingName,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _saveName(),
            ),
          ),
          const SizedBox(height: 10),
          AppButton(
            label: _savingName ? '保存中…' : '保存昵称',
            loading: _savingName,
            expand: true,
            onPressed: _savingName ? null : _saveName,
          ),
          const AppSectionLabel('修改密码'),
          AuthGroupCard(
            focused: _passwordGroupFocused,
            child: Column(
              children: [
                AuthFieldRow(
                  controller: _oldPassword,
                  focusNode: _oldFocus,
                  icon: Icons.lock_outline_rounded,
                  hint: '当前密码',
                  focused: _oldFocus.hasFocus,
                  enabled: !_savingPassword,
                  obscure: _obscure,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _newFocus.requestFocus(),
                ),
                const AuthGroupDivider(),
                AuthFieldRow(
                  controller: _newPassword,
                  focusNode: _newFocus,
                  icon: Icons.lock_outline_rounded,
                  hint: '新密码（至少 8 位）',
                  focused: _newFocus.hasFocus,
                  enabled: !_savingPassword,
                  obscure: _obscure,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _confirmFocus.requestFocus(),
                  suffix: IconButton(
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 19,
                      color: tokens.sub,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    tooltip: _obscure ? '显示密码' : '隐藏密码',
                  ),
                ),
                const AuthGroupDivider(),
                AuthFieldRow(
                  controller: _confirmPassword,
                  focusNode: _confirmFocus,
                  icon: Icons.lock_outline_rounded,
                  hint: '确认新密码',
                  focused: _confirmFocus.hasFocus,
                  enabled: !_savingPassword,
                  obscure: _obscure,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _savePassword(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '修改后其他设备上的登录会失效，实时通道凭证同时轮换。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 12),
          AppButton(
            label: _savingPassword ? '正在修改…' : '修改密码',
            loading: _savingPassword,
            variant: AppButtonVariant.soft,
            expand: true,
            onPressed: _savingPassword ? null : _savePassword,
          ),
          const AppSectionLabel('账号'),
          AppList(
            children: [
              AppListRow(
                title: '退出登录',
                subtitle: '清空本机缓存，回到登录页',
                trailing: Icon(Icons.logout, size: 18, color: tokens.bad),
                onTap: _logout,
                isLast: true,
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _initial(String label) {
    if (label.isEmpty) return '?';
    return label.characters.first.toUpperCase();
  }

  Future<void> _saveName() async {
    final name = _displayName.text.trim();
    if (name.isEmpty) {
      showAppToast(context, '昵称不能为空');
      return;
    }
    setState(() => _savingName = true);
    final error = await ref.read(authProvider.notifier).updateProfile(name);
    if (!mounted) return;
    setState(() => _savingName = false);
    showAppToast(context, error ?? '昵称已更新');
  }

  Future<void> _savePassword() async {
    FocusScope.of(context).unfocus();
    if (_oldPassword.text.isEmpty) {
      showAppToast(context, '请填写当前密码');
      return;
    }
    final passwordError = validatePassword(_newPassword.text);
    if (passwordError != null) {
      showAppToast(context, passwordError);
      return;
    }
    if (_newPassword.text != _confirmPassword.text) {
      showAppToast(context, '两次输入的新密码不一致');
      return;
    }
    setState(() => _savingPassword = true);
    final error = await ref
        .read(authProvider.notifier)
        .changePassword(_oldPassword.text, _newPassword.text);
    if (!mounted) return;
    setState(() => _savingPassword = false);
    if (error != null) {
      showAppToast(context, error);
      return;
    }
    _oldPassword.clear();
    _newPassword.clear();
    _confirmPassword.clear();
    showAppToast(context, '密码已修改，其他设备需重新登录');
  }

  Future<void> _logout() async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('退出登录？'),
        content: const Text('会清空本机的设备绑定和缓存，需要用账号重新登录。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(deviceProvider.notifier).clearLocal();
    await ref.read(authProvider.notifier).logout();
    if (mounted) context.go(RoutePaths.login);
  }
}
