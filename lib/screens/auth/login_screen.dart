import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/app_config.dart';
import '../../providers/auth_provider.dart';
import '../../providers/bootstrap_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/status_banner.dart';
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

  @override
  void initState() {
    super.initState();
    _email = TextEditingController();
    _password = TextEditingController();
    _emailFocus = FocusNode()..addListener(_syncFocus);
    _passwordFocus = FocusNode()..addListener(_syncFocus);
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

    ref.listen<AuthState>(authProvider, (previous, next) {
      if (previous?.isLoggedIn != true && next.isLoggedIn && mounted) {
        ref.read(bootstrapProvider.notifier).refresh();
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
                                        fontSize: 11.5,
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
                                            fontSize: 31,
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
                                        fontSize: 13.5,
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
                                                  _passwordFocus.requestFocus(),
                                            ),
                                            const AuthGroupDivider(),
                                            AuthFieldRow(
                                              controller: _password,
                                              focusNode: _passwordFocus,
                                              icon: Icons.lock_outline_rounded,
                                              hint: '密码',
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
                                          onTap: () => context.push(
                                            RoutePaths.register,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 22),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.lock_outline_rounded,
                                          size: 11,
                                          color: tokens.sub,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '数据只关联你自己的账号',
                                          style: TextStyle(
                                            fontSize: 10.5,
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
    if (email.isEmpty || !email.contains('@')) {
      showAppToast(context, '请填写有效邮箱');
      return;
    }
    if (_password.text.isEmpty) {
      showAppToast(context, '请填写密码');
      return;
    }
    await ref.read(authProvider.notifier).login(email, _password.text);
  }
}

