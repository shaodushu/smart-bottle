import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/auth_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_toast.dart';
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
  String? _emailError;
  String? _codeError;
  String? _passwordError;
  String? _confirmError;
  String _lastEmail = '';
  String _lastCode = '';
  String _lastPassword = '';
  String _lastConfirm = '';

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
    _email = TextEditingController()..addListener(_syncTexts);
    _code = TextEditingController()..addListener(_syncTexts);
    _password = TextEditingController()..addListener(_syncTexts);
    _confirm = TextEditingController()..addListener(_syncTexts);
    _emailFocus = FocusNode()..addListener(_syncFocus);
    _codeFocus = FocusNode()..addListener(_syncFocus);
    _passwordFocus = FocusNode()..addListener(_syncFocus);
    _confirmFocus = FocusNode()..addListener(_syncFocus);
  }

  void _syncFocus() {
    if (mounted) setState(() {});
  }

  void _syncTexts() {
    final emailChanged = _email.text != _lastEmail;
    final codeChanged = _code.text != _lastCode;
    final passwordChanged = _password.text != _lastPassword;
    final confirmChanged = _confirm.text != _lastConfirm;
    if (!emailChanged && !codeChanged && !passwordChanged && !confirmChanged) {
      return;
    }
    if (mounted) {
      setState(() {
        if (emailChanged) {
          _lastEmail = _email.text;
          _emailError = null;
        }
        if (codeChanged) {
          _lastCode = _code.text;
          _codeError = null;
        }
        if (passwordChanged) {
          _lastPassword = _password.text;
          _passwordError = null;
        }
        if (confirmChanged) {
          _lastConfirm = _confirm.text;
          _confirmError = null;
        }
      });
    }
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
          const Positioned.fill(child: AuthAmbientGlow()),
          SafeArea(
            child: Column(
              children: [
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
                                            fontSize: 28,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.6,
                                            height: 1.15,
                                          ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '输入注册邮箱，验证后即可设置新密码。',
                                      style: TextStyle(
                                        fontSize: 13,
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
                                              icon: CupertinoIcons.mail,
                                              hint: '注册邮箱',
                                              errorText: _emailError,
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
                                              icon: CupertinoIcons.chat_bubble,
                                              hint: '验证码',
                                              errorText: _codeError,
                                              focused: _codeFocus.hasFocus,
                                              enabled: !auth.busy,
                                              keyboardType:
                                                  TextInputType.number,
                                              textInputAction:
                                                  TextInputAction.next,
                                              autofillHints: const [
                                                AutofillHints.oneTimeCode,
                                              ],
                                              onSubmitted: (_) =>
                                                  _passwordFocus.requestFocus(),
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
                                              icon: CupertinoIcons.lock,
                                              hint: '新密码（至少 8 位）',
                                              errorText: _passwordError,
                                              focused: _passwordFocus.hasFocus,
                                              enabled: !auth.busy,
                                              obscure: _obscure,
                                              textInputAction:
                                                  TextInputAction.next,
                                              autofillHints: const [
                                                AutofillHints.newPassword,
                                              ],
                                              onSubmitted: (_) =>
                                                  _confirmFocus.requestFocus(),
                                              suffix: IconButton(
                                                onPressed: () => setState(
                                                  () => _obscure = !_obscure,
                                                ),
                                                icon: Icon(
                                                  _obscure
                                                      ? Icons
                                                            .visibility_outlined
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
                                              icon: CupertinoIcons.lock,
                                              hint: '确认新密码',
                                              errorText: _confirmError,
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
                                          CupertinoIcons.info,
                                          size: 12,
                                          color: tokens.sub,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '重置成功后，其他设备需要重新登录',
                                          style: TextStyle(
                                            fontSize: 11,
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
      setState(() => _emailError = emailError);
      _emailFocus.requestFocus();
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
    showAppToast(context, '如果邮箱已注册，验证码已发送', tone: AppToastTone.success);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final emailError = validateEmail(_email.text);
    final codeError = _code.text.trim().isEmpty ? '请填写邮箱验证码' : null;
    final passwordError = validatePassword(_password.text);
    final confirmError = _confirmErrorFor(passwordError);
    if (emailError != null ||
        codeError != null ||
        passwordError != null ||
        confirmError != null) {
      setState(() {
        _emailError = emailError;
        _codeError = codeError;
        _passwordError = passwordError;
        _confirmError = confirmError;
      });
      if (emailError != null) {
        _emailFocus.requestFocus();
      } else if (codeError != null) {
        _codeFocus.requestFocus();
      } else if (passwordError != null) {
        _passwordFocus.requestFocus();
      } else {
        _confirmFocus.requestFocus();
      }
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
