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
  late final FocusNode _emailFocus;
  late final FocusNode _codeFocus;
  late final FocusNode _passwordFocus;
  late final FocusNode _confirmFocus;
  late final FocusNode _displayNameFocus;
  bool _obscure = true;
  bool _sendingCode = false;

  List<FocusNode> get _focusNodes => [
    _emailFocus,
    _codeFocus,
    _passwordFocus,
    _confirmFocus,
    _displayNameFocus,
  ];

  bool get _groupFocused => _focusNodes.any((node) => node.hasFocus);

  @override
  void initState() {
    super.initState();
    _email = TextEditingController();
    _code = TextEditingController();
    _password = TextEditingController();
    _confirm = TextEditingController();
    _displayName = TextEditingController();
    _emailFocus = FocusNode()..addListener(_syncFocus);
    _codeFocus = FocusNode()..addListener(_syncFocus);
    _passwordFocus = FocusNode()..addListener(_syncFocus);
    _confirmFocus = FocusNode()..addListener(_syncFocus);
    _displayNameFocus = FocusNode()..addListener(_syncFocus);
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
    _displayName.dispose();
    _emailFocus.dispose();
    _codeFocus.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    _displayNameFocus.dispose();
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
                                      '创建账号',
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
                                      '用邮箱注册，验证码 10 分钟内有效。',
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
                                              hint: '邮箱',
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
                                              hint: '密码（至少 8 位）',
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
                                              hint: '确认密码',
                                              focused: _confirmFocus.hasFocus,
                                              enabled: !auth.busy,
                                              obscure: _obscure,
                                              textInputAction:
                                                  TextInputAction.next,
                                              autofillHints: const [
                                                AutofillHints.newPassword,
                                              ],
                                              onSubmitted: (_) =>
                                                  _displayNameFocus
                                                      .requestFocus(),
                                            ),
                                            const AuthGroupDivider(),
                                            AuthFieldRow(
                                              controller: _displayName,
                                              focusNode: _displayNameFocus,
                                              icon: Icons.person_outline_rounded,
                                              hint: '昵称（可选）',
                                              focused: _displayNameFocus.hasFocus,
                                              enabled: !auth.busy,
                                              textInputAction:
                                                  TextInputAction.done,
                                              autofillHints: const [
                                                AutofillHints.nickname,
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
                                      label: auth.busy ? '正在注册…' : '注册并登录',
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
                                        Text(
                                          '已有账号？',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w400,
                                            color: tokens.sub,
                                          ),
                                        ),
                                        AuthLink(
                                          label: '去登录',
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
        .sendCode(_email.text, 'register');
    if (!mounted) return;
    setState(() => _sendingCode = false);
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

