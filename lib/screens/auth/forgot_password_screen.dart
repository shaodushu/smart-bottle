import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/status_banner.dart';
import 'auth_common.dart';
import 'auth_widgets.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen>
    with EmailCodeCountdown {
  late final TextEditingController _email;
  late final TextEditingController _code;
  late final TextEditingController _password;
  late final TextEditingController _confirm;
  late final FocusNode _emailFocus;
  late final FocusNode _codeFocus;
  late final FocusNode _passwordFocus;
  late final FocusNode _confirmFocus;
  bool _obscure = true;
  bool _sendingCode = false;

  List<FocusNode> get _focusNodes => [
    _emailFocus,
    _codeFocus,
    _passwordFocus,
    _confirmFocus,
  ];

  bool get _groupFocused => _focusNodes.any((node) => node.hasFocus);

  @override
  void initState() {
    super.initState();
    _email = TextEditingController();
    _code = TextEditingController();
    _password = TextEditingController();
    _confirm = TextEditingController();
    _emailFocus = FocusNode()..addListener(_syncFocus);
    _codeFocus = FocusNode()..addListener(_syncFocus);
    _passwordFocus = FocusNode()..addListener(_syncFocus);
    _confirmFocus = FocusNode()..addListener(_syncFocus);
  }

  void _syncFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    _emailFocus.dispose();
    _codeFocus.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final auth = ref.watch(authProvider);

    return Scaffold(
      backgroundColor: tokens.screenBg,
      body: Stack(
        children: [
          if (!tokens.isMinimal) const Positioned.fill(child: AuthAmbientGlow()),
          SafeArea(
            child: Column(
              children: [
                const StatusBannerHost(),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                    child: AuthBackButton(
                      label: '登录',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight - 32,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 380),
                              child: AuthEntrance(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      '找回密码',
                                      style: Theme.of(context)
                                          .textTheme
                                          .displaySmall
                                          ?.copyWith(
                                            fontSize: 31,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.6,
                                            height: 1.15,
                                          ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '输入注册邮箱，验证后即可设置新密码。',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w400,
                                        height: 1.55,
                                        color: tokens.sub,
                                      ),
                                    ),
                                    const SizedBox(height: 26),
                                    AuthGroupCard(
                                      focused: _groupFocused,
                                      child: AutofillGroup(
                                        child: Column(
                                          children: [
                                            AuthFieldRow(
                                              controller: _email,
                                              focusNode: _emailFocus,
                                              icon: Icons.mail_outline_rounded,
                                              hint: '注册邮箱',
                                              focused: _emailFocus.hasFocus,
                                              enabled: !auth.busy,
                                              keyboardType:
                                                  TextInputType.emailAddress,
                                              textInputAction:
                                                  TextInputAction.next,
                                              autofillHints: const [
                                                AutofillHints.email,
                                              ],
                                              onSubmitted: (_) =>
                                                  _codeFocus.requestFocus(),
                                            ),
                                            const AuthGroupDivider(),
                                            AuthFieldRow(
                                              controller: _code,
                                              focusNode: _codeFocus,
                                              icon: Icons.sms_outlined,
                                              hint: '验证码',
                                              focused: _codeFocus.hasFocus,
                                              enabled: !auth.busy,
                                              keyboardType: TextInputType.number,
                                              textInputAction:
                                                  TextInputAction.next,
                                              autofillHints: const [
                                                AutofillHints.oneTimeCode,
                                              ],
                                              onSubmitted: (_) => _passwordFocus
                                                  .requestFocus(),
                                              trailing: AuthSendCodeAction(
                                                enabled:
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
                                              icon: Icons.lock_outline_rounded,
                                              hint: '新密码（至少 8 位）',
                                              focused: _passwordFocus.hasFocus,
                                              enabled: !auth.busy,
                                              obscure: _obscure,
                                              textInputAction:
                                                  TextInputAction.next,
                                              autofillHints: const [
                                                AutofillHints.newPassword,
                                              ],
                                              onSubmitted: (_) => _confirmFocus
                                                  .requestFocus(),
                                              suffix: IconButton(
                                                onPressed: () => setState(
                                                  () => _obscure = !_obscure,
                                                ),
                                                icon: Icon(
                                                  _obscure
                                                      ? Icons.visibility_outlined
                                                      : Icons
                                                            .visibility_off_outlined,
                                                  size: 19,
                                                  color: tokens.sub,
                                                ),
                                                padding: EdgeInsets.zero,
                                                constraints:
                                                    const BoxConstraints.tightFor(
                                                      width: 44,
                                                      height: 44,
                                                    ),
                                                tooltip: _obscure
                                                    ? '显示密码'
                                                    : '隐藏密码',
                                              ),
                                            ),
                                            const AuthGroupDivider(),
                                            AuthFieldRow(
                                              controller: _confirm,
                                              focusNode: _confirmFocus,
                                              icon: Icons.lock_outline_rounded,
                                              hint: '确认新密码',
                                              focused: _confirmFocus.hasFocus,
                                              enabled: !auth.busy,
                                              obscure: _obscure,
                                              textInputAction:
                                                  TextInputAction.done,
                                              autofillHints: const [
                                                AutofillHints.newPassword,
                                              ],
                                              onSubmitted: (_) => _submit(),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (auth.error != null) ...[
                                      const SizedBox(height: 10),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        child: AuthErrorBox(
                                          message: auth.error!,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 20),
                                    AppButton(
                                      label: auth.busy ? '正在重置…' : '重置密码',
                                      loading: auth.busy,
                                      expand: true,
                                      height: 52,
                                      onPressed: auth.busy ? null : _submit,
                                    ),
                                    const SizedBox(height: 18),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.info_outline_rounded,
                                          size: 12,
                                          color: tokens.sub,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '重置成功后，其他设备需要重新登录',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            letterSpacing: 0.2,
                                            color: tokens.sub,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          '想起密码了？',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w400,
                                            color: tokens.sub,
                                          ),
                                        ),
                                        AuthLink(
                                          label: '返回登录',
                                          onTap: () =>
                                              context.go(RoutePaths.login),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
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
    setState(() => _sendingCode = true);
    final error = await ref
        .read(authProvider.notifier)
        .sendCode(_email.text, 'reset');
    if (!mounted) return;
    setState(() => _sendingCode = false);
    if (error != null) {
      showAppToast(context, error);
      return;
    }
    startCodeCountdown(60);
    showAppToast(context, '如果邮箱已注册，验证码已发送');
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
    final error = await ref
        .read(authProvider.notifier)
        .resetPassword(
          email: _email.text,
          code: _code.text,
          newPassword: _password.text,
        );
    if (!mounted) return;
    if (error != null) {
      showAppToast(context, error);
      return;
    }
    showAppToast(context, '密码已重置，请用新密码登录');
    context.go(RoutePaths.login);
  }
}
