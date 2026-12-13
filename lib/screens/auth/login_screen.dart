import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/app_config.dart';
import '../../providers/auth_provider.dart';
import '../../providers/bootstrap_provider.dart';
import '../../providers/device_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import 'auth_widgets.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  late final TextEditingController _email;
  late final TextEditingController _password;
  late final FocusNode _emailFocus;
  late final FocusNode _passwordFocus;
  bool _obscure = true;
  String? _emailError;
  String? _passwordError;
  String _lastEmailText = '';
  String _lastPasswordText = '';

  @override
  void initState() {
    super.initState();
    _email = TextEditingController()..addListener(_syncTexts);
    _password = TextEditingController()..addListener(_syncTexts);
    _emailFocus = FocusNode()..addListener(_syncFocus);
    _passwordFocus = FocusNode()..addListener(_syncFocus);
  }

  void _syncTexts() {
    final emailChanged = _email.text != _lastEmailText;
    final passwordChanged = _password.text != _lastPasswordText;
    if (!emailChanged && !passwordChanged) return;
    if (mounted) {
      setState(() {
        if (emailChanged) {
          _lastEmailText = _email.text;
          _emailError = null;
        }
        if (passwordChanged) {
          _lastPasswordText = _password.text;
          _passwordError = null;
        }
      });
    }
  }

  void _syncFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  bool get _groupFocused => _emailFocus.hasFocus || _passwordFocus.hasFocus;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final auth = ref.watch(authProvider);

    ref.listen<AuthState>(authProvider, (previous, next) async {
      if (previous?.isLoggedIn != true && next.isLoggedIn && mounted) {
        await ref.read(bootstrapProvider.notifier).refresh();
        if (!context.mounted) return;
        final paired = ref.read(deviceProvider).paired;
        context.go(paired ? RoutePaths.home : RoutePaths.addDevice);
      }
    });

    return Scaffold(
      backgroundColor: tokens.screenBg,
      body: Stack(
        children: [
          const Positioned.fill(child: AuthAmbientGlow()),
          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight - 48,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 380),
                              child: AuthEntrance(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const AuthAppMark(),
                                    const SizedBox(height: 22),
                                    Text(
                                      '${AppConfig.appName} · ${AppConfig.appSubtitle}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.5,
                                        color: tokens.sub,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      '欢迎回来',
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
                                      '登录后只能看到你绑定的设备与数据。',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w400,
                                        height: 1.55,
                                        color: tokens.sub,
                                      ),
                                    ),
                                    const SizedBox(height: 30),
                                    AuthGroupCard(
                                      focused: _groupFocused,
                                      child: AutofillGroup(
                                        child: Column(
                                          children: [
                                            AuthFieldRow(
                                              controller: _email,
                                              focusNode: _emailFocus,
                                              icon: CupertinoIcons.mail,
                                              hint: '邮箱',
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
                                                  _passwordFocus.requestFocus(),
                                            ),
                                            const AuthGroupDivider(),
                                            AuthFieldRow(
                                              controller: _password,
                                              focusNode: _passwordFocus,
                                              icon: CupertinoIcons.lock,
                                              hint: '密码',
                                              errorText: _passwordError,
                                              focused: _passwordFocus.hasFocus,
                                              enabled: !auth.busy,
                                              obscure: _obscure,
                                              textInputAction:
                                                  TextInputAction.done,
                                              autofillHints: const [
                                                AutofillHints.password,
                                              ],
                                              onSubmitted: (_) => _submit(),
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
                                    const SizedBox(height: 2),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: AuthLink(
                                        label: '忘记密码？',
                                        onTap: () => context.push(
                                          RoutePaths.forgotPassword,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    AppButton(
                                      label: auth.busy ? '正在登录…' : '登录',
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
                                          '还没有账号？',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w400,
                                            color: tokens.sub,
                                          ),
                                        ),
                                        AuthLink(
                                          label: '注册新账号',
                                          onTap: () =>
                                              context.push(RoutePaths.register),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 22),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          CupertinoIcons.lock,
                                          size: 11,
                                          color: tokens.sub,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '数据只关联你自己的账号',
                                          style: TextStyle(
                                            fontSize: 11,
                                            letterSpacing: 0.2,
                                            color: tokens.sub,
                                          ),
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

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    final emailError = email.isEmpty
        ? '请填写邮箱'
        : (!email.contains('@') ? '邮箱格式不正确' : null);
    final passwordError = _password.text.isEmpty ? '请填写密码' : null;
    if (emailError != null || passwordError != null) {
      setState(() {
        _emailError = emailError;
        _passwordError = passwordError;
      });
      if (emailError != null) {
        _emailFocus.requestFocus();
      } else {
        _passwordFocus.requestFocus();
      }
      return;
    }
    await ref.read(authProvider.notifier).login(email, _password.text);
  }
}
