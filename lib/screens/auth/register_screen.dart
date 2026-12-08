import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_toast.dart';
import 'auth_common.dart';
import 'auth_widgets.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen>
    with EmailCodeCountdown {
  late final TextEditingController _email;
  late final TextEditingController _code;
  late final TextEditingController _password;
  late final TextEditingController _confirm;
  late final TextEditingController _displayName;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _email = TextEditingController();
    _code = TextEditingController();
    _password = TextEditingController();
    _confirm = TextEditingController();
    _displayName = TextEditingController();
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    _displayName.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final auth = ref.watch(authProvider);

    ref.listen<AuthState>(authProvider, (previous, next) {
      if (previous?.isLoggedIn != true && next.isLoggedIn && mounted) {
        showAppToast(context, '注册成功，已登录');
        context.go(RoutePaths.home);
      }
    });

    return PageScaffold(
      title: '注册',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          Text(
            '用邮箱注册，验证码会发到邮箱；没配 SMTP 时验证码写在服务端日志里。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              children: [
                AuthField(
                  controller: _email,
                  label: '邮箱',
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: AuthField(
                        controller: _code,
                        label: '验证码',
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [
                          AutofillHints.oneTimeCode,
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 108,
                      child: AppButton(
                        label: codeSending
                            ? '${codeSecondsLeft}s 后重发'
                            : '获取验证码',
                        variant: AppButtonVariant.ghost,
                        loading: auth.busy && !codeSending,
                        onPressed: codeSending ? null : _sendCode,
                        height: 46,
                        horizontalPadding: 6,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                AuthField(
                  controller: _password,
                  label: '密码（至少 8 位）',
                  obscure: _obscure,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.newPassword],
                ),
                const SizedBox(height: 10),
                AuthField(
                  controller: _confirm,
                  label: '确认密码',
                  obscure: _obscure,
                  textInputAction: TextInputAction.next,
                  suffix: IconButton(
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 19,
                      color: tokens.sub,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                AuthField(
                  controller: _displayName,
                  label: '昵称（可选）',
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
                if (auth.error != null) ...[
                  const SizedBox(height: 12),
                  AuthErrorBox(message: auth.error!),
                ],
                const SizedBox(height: 16),
                AppButton(
                  label: auth.busy ? '正在注册…' : '注册并登录',
                  loading: auth.busy,
                  expand: true,
                  onPressed: auth.busy ? null : _submit,
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: AuthLink(
              label: '已有账号，去登录',
              onTap: () => context.go(RoutePaths.login),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _sendCode() async {
    final emailError = validateEmail(_email.text);
    if (emailError != null) {
      showAppToast(context, emailError);
      return;
    }
    final error = await ref
        .read(authProvider.notifier)
        .sendCode(_email.text, 'register');
    if (!mounted) return;
    if (error != null) {
      showAppToast(context, error);
      return;
    }
    startCodeCountdown(60);
    showAppToast(context, '验证码已发送，10 分钟内有效');
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final emailError = validateEmail(_email.text);
    if (emailError != null) {
      showAppToast(context, emailError);
      return;
    }
    if (_code.text.trim().isEmpty) {
      showAppToast(context, '请填写邮箱验证码');
      return;
    }
    final passwordError = validatePassword(_password.text);
    if (passwordError != null) {
      showAppToast(context, passwordError);
      return;
    }
    if (_password.text != _confirm.text) {
      showAppToast(context, '两次输入的密码不一致');
      return;
    }
    await ref
        .read(authProvider.notifier)
        .register(
          email: _email.text,
          code: _code.text,
          password: _password.text,
          displayName: _displayName.text,
        );
  }
}
