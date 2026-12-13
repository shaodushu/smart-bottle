import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_section_label.dart';
import '../../widgets/app_toast.dart';
import '../auth/auth_common.dart';
import '../auth/auth_widgets.dart';

/// 已登录账号的重置密码页：验证码发到账号邮箱，不再要求当前密码。
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen>
    with EmailCodeCountdown {
  late final TextEditingController _code;
  late final TextEditingController _password;
  late final TextEditingController _confirm;
  late final FocusNode _codeFocus;
  late final FocusNode _passwordFocus;
  late final FocusNode _confirmFocus;
  bool _sendingCode = false;
  bool _obscure = true;
  String? _codeError;
  String? _passwordError;
  String? _confirmError;

  bool get _groupFocused =>
      _codeFocus.hasFocus || _passwordFocus.hasFocus || _confirmFocus.hasFocus;

  @override
  void initState() {
    super.initState();
    _code = TextEditingController()..addListener(_clearErrors);
    _password = TextEditingController()..addListener(_clearErrors);
    _confirm = TextEditingController()..addListener(_clearErrors);
    _codeFocus = FocusNode()..addListener(_syncFocus);
    _passwordFocus = FocusNode()..addListener(_syncFocus);
    _confirmFocus = FocusNode()..addListener(_syncFocus);
  }

  void _syncFocus() {
    if (mounted) setState(() {});
  }

  void _clearErrors() {
    if (_codeError == null && _passwordError == null && _confirmError == null) {
      return;
    }
    setState(() {
      _codeError = null;
      _passwordError = null;
      _confirmError = null;
    });
  }

  @override
  void dispose() {
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    _codeFocus.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final auth = ref.watch(authProvider);
    final email = auth.user?.email ?? '';

    return AppPageScaffold(
      title: '重置密码',
      children: [
        const AppSectionLabel('验证邮箱'),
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
                child: Icon(
                  CupertinoIcons.mail,
                  size: 21,
                  color: tokens.accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '验证码会发送到',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      email.isEmpty ? '当前账号没有邮箱' : email,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: tokens.fg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const AppSectionLabel('验证码与新密码'),
        AuthGroupCard(
          focused: _groupFocused,
          child: Column(
            children: [
              AuthFieldRow(
                controller: _code,
                focusNode: _codeFocus,
                icon: CupertinoIcons.chat_bubble,
                hint: '邮箱验证码',
                errorText: _codeError,
                focused: _codeFocus.hasFocus,
                enabled: !auth.busy,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.oneTimeCode],
                onSubmitted: (_) => _passwordFocus.requestFocus(),
                trailing: AuthSendCodeAction(
                  enabled:
                      email.isNotEmpty &&
                      !codeSending &&
                      !_sendingCode &&
                      !auth.busy,
                  label: codeSending
                      ? '${codeSecondsLeft}s 后重发'
                      : _sendingCode
                      ? '发送中…'
                      : '获取验证码',
                  onTap: _sendCode,
                ),
              ),
              const AuthGroupDivider(),
              AuthFieldRow(
                controller: _password,
                focusNode: _passwordFocus,
                icon: CupertinoIcons.lock,
                hint: '新密码（至少 8 位）',
                errorText: _passwordError,
                focused: _passwordFocus.hasFocus,
                enabled: !auth.busy,
                obscure: _obscure,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
                onSubmitted: (_) => _confirmFocus.requestFocus(),
                suffix: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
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
                controller: _confirm,
                focusNode: _confirmFocus,
                icon: CupertinoIcons.lock,
                hint: '确认新密码',
                errorText: _confirmError,
                focused: _confirmFocus.hasFocus,
                enabled: !auth.busy,
                obscure: _obscure,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.newPassword],
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppButton(
          label: auth.busy ? '正在重置…' : '重置密码',
          loading: auth.busy,
          expand: true,
          onPressed: auth.busy ? null : _submit,
        ),
        const SizedBox(height: 12),
        Text(
          '重置成功后，服务端会撤销登录会话；本机缓存会清空，请用新密码重新登录。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Future<void> _sendCode() async {
    final email = ref.read(authProvider).user?.email ?? '';
    if (email.isEmpty) {
      showAppToast(context, '当前账号没有可用的邮箱');
      return;
    }
    setState(() => _sendingCode = true);
    final error = await ref
        .read(authProvider.notifier)
        .sendCode(email, 'reset');
    if (!mounted) return;
    setState(() => _sendingCode = false);
    if (error != null) {
      showAppToast(context, error);
      return;
    }
    startCodeCountdown(60);
    showAppToast(context, '如果邮箱已注册，验证码已发送', tone: AppToastTone.success);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final codeError = _code.text.trim().isEmpty ? '请填写邮箱验证码' : null;
    final passwordError = validatePassword(_password.text);
    final confirmError = _confirmErrorFor(passwordError);
    if (codeError != null || passwordError != null || confirmError != null) {
      setState(() {
        _codeError = codeError;
        _passwordError = passwordError;
        _confirmError = confirmError;
      });
      if (codeError != null) {
        _codeFocus.requestFocus();
      } else if (passwordError != null) {
        _passwordFocus.requestFocus();
      } else {
        _confirmFocus.requestFocus();
      }
      return;
    }
    final email = ref.read(authProvider).user?.email ?? '';
    final error = await ref
        .read(authProvider.notifier)
        .resetPassword(
          email: email,
          code: _code.text,
          newPassword: _password.text,
        );
    if (!mounted) return;
    if (error != null) {
      showAppToast(context, error);
      return;
    }
    showAppToast(context, '密码已重置，请用新密码登录', tone: AppToastTone.success);
    context.go(RoutePaths.login);
  }

  String? _confirmErrorFor(String? passwordError) {
    if (passwordError != null) return null;
    if (_confirm.text.isEmpty) return '请再次输入密码';
    if (_password.text != _confirm.text) return '两次输入的密码不一致';
    return null;
  }
}
