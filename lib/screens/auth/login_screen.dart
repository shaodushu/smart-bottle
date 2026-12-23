import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/app_config.dart';
import '../../config/api_config.dart';
import '../../providers/auth_provider.dart';
import '../../providers/bootstrap_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/sketch/paper_background.dart';
import 'auth_common.dart';
import 'auth_widgets.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.next});

  /// 登录成功后要回到的站内路径；为空时回首页。
  final String? next;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with EmailCodeCountdown {
  late final TextEditingController _email;
  late final TextEditingController _code;
  late final FocusNode _emailFocus;
  late final FocusNode _codeFocus;
  bool _sendingCode = false;
  bool _rescanning = false;
  String? _emailError;
  String? _codeError;
  String _lastEmailText = '';
  String _lastCodeText = '';

  @override
  void initState() {
    super.initState();
    _email = TextEditingController()..addListener(_syncTexts);
    _code = TextEditingController()..addListener(_syncTexts);
    _emailFocus = FocusNode()..addListener(_syncFocus);
    _codeFocus = FocusNode()..addListener(_syncFocus);
  }

  void _syncTexts() {
    final emailChanged = _email.text != _lastEmailText;
    final codeChanged = _code.text != _lastCodeText;
    if (!emailChanged && !codeChanged) return;
    if (mounted) {
      setState(() {
        if (emailChanged) {
          _lastEmailText = _email.text;
          _emailError = null;
        }
        if (codeChanged) {
          _lastCodeText = _code.text;
          _codeError = null;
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
    _code.dispose();
    _emailFocus.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  bool get _groupFocused => _emailFocus.hasFocus || _codeFocus.hasFocus;

  /// 只接受站内绝对路径，避免被外部链接带偏；默认回首页。
  String get _targetAfterLogin {
    final next = widget.next;
    if (next == null ||
        !next.startsWith('/') ||
        next.startsWith('//') ||
        next == RoutePaths.login) {
      return RoutePaths.home;
    }
    return next;
  }

  void _back() {
    FocusScope.of(context).unfocus();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.home);
    }
  }

  /// 登录成功后的去向：先回首页再 push 二级页，保证返回键能回到首页；
  /// 底部 4 Tab 直接 go，保留 Shell 的 Tab 选择。
  void _goAfterLogin() {
    const shellRoutes = {
      RoutePaths.home,
      RoutePaths.drink,
      RoutePaths.posture,
      RoutePaths.settings,
    };
    final target = _targetAfterLogin;
    final path = Uri.tryParse(target)?.path ?? target;
    if (shellRoutes.contains(path)) {
      context.go(target);
    } else {
      context.go(RoutePaths.home);
      context.push(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final auth = ref.watch(authProvider);

    ref.listen<AuthState>(authProvider, (previous, next) async {
      if (previous?.isLoggedIn != true && next.isLoggedIn && mounted) {
        final created = next.session?.isNewUser == true;
        showAppToast(
          context,
          created ? '账号已创建，欢迎！' : '登录成功',
          tone: AppToastTone.success,
        );
        await ref.read(bootstrapProvider.notifier).refresh();
        if (!context.mounted) return;
        _goAfterLogin();
      }
    });

    return Scaffold(
      backgroundColor: tokens.screenBg,
      body: PaperBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Semantics(
                    button: true,
                    label: '返回',
                    child: GestureDetector(
                      onTap: _back,
                      behavior: HitTestBehavior.opaque,
                      child: SizedBox(
                        height: 44,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppIcon(
                              AppIcons.backArrow,
                              size: 18,
                              color: tokens.sub,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '返回',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: tokens.sub,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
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
                                  const AuthAppMark(size: 196),
                                  const SizedBox(height: 18),
                                  Text(
                                    '${AppConfig.appName} · ${AppConfig.appSubtitle}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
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
                                          fontSize: 26,
                                          fontWeight: FontWeight.w500,
                                          height: 1.15,
                                        ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '输入邮箱验证码即可登录，无需密码。',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w400,
                                      height: 1.55,
                                      color: tokens.sub,
                                    ),
                                  ),
                                  const SizedBox(height: 24),
                                  AuthGroupCard(
                                    focused: _groupFocused,
                                    child: AutofillGroup(
                                      child: Column(
                                        children: [
                                          AuthFieldRow(
                                            controller: _email,
                                            focusNode: _emailFocus,
                                            icon: AppIcons.mail,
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
                                                _codeFocus.requestFocus(),
                                          ),
                                          const AuthGroupDivider(),
                                          AuthFieldRow(
                                            controller: _code,
                                            focusNode: _codeFocus,
                                            icon: AppIcons.chatBubble,
                                            hint: '验证码',
                                            errorText: _codeError,
                                            focused: _codeFocus.hasFocus,
                                            enabled: !auth.busy,
                                            keyboardType: TextInputType.number,
                                            textInputAction:
                                                TextInputAction.done,
                                            autofillHints: const [
                                              AutofillHints.oneTimeCode,
                                            ],
                                            onSubmitted: (_) => _submit(),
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
                                      child: AuthErrorBox(message: auth.error!),
                                    ),
                                  ],
                                  const SizedBox(height: 20),
                                  AppButton(
                                    label: auth.busy ? '正在登录…' : '登录',
                                    loading: auth.busy,
                                    expand: true,
                                    height: 48,
                                    onPressed: auth.busy || _sendingCode
                                        ? null
                                        : _submit,
                                  ),
                                  const SizedBox(height: 18),
                                  Text(
                                    '未注册的邮箱会自动创建账号，昵称和头像由系统随机分配。',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w400,
                                      height: 1.55,
                                      color: tokens.sub,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      AppIcon(
                                        AppIcons.lock,
                                        size: 12,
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
                                  const SizedBox(height: 8),
                                  GestureDetector(
                                    onTap: _rescanServer,
                                    behavior: HitTestBehavior.opaque,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        AppIcon(
                                          AppIcons.wifi,
                                          size: 13,
                                          color: tokens.sub,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          _rescanning
                                              ? '正在检测服务器…'
                                              : '服务器：${ApiConfig.activeHost} · 重新检测',
                                          style: TextStyle(
                                            fontSize: 11,
                                            letterSpacing: 0.2,
                                            color: tokens.sub,
                                            decoration:
                                                TextDecoration.underline,
                                            decorationColor: tokens.sub,
                                          ),
                                        ),
                                      ],
                                    ),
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
      ),
    );
  }

  /// 一键重新检测服务器：手机在「家里 WiFi / 手机热点」之间切换后点这里即可。
  Future<void> _rescanServer() async {
    if (_rescanning) return;
    setState(() => _rescanning = true);
    final changed = await ApiConfig.resolveHost(force: true, deep: true);
    if (!mounted) return;
    setState(() => _rescanning = false);
    showAppToast(
      context,
      changed
          ? '已切换到服务器 ${ApiConfig.activeHost}'
          : '当前服务器：${ApiConfig.activeHost}',
      tone: AppToastTone.success,
    );
    if (ref.read(authProvider).isLoggedIn) {
      await ref.read(authProvider.notifier).refreshMe();
    }
  }

  Future<void> _sendCode() async {
    final emailError = validateEmail(_email.text);
    if (emailError != null) {
      setState(() => _emailError = emailError);
      _emailFocus.requestFocus();
      return;
    }
    setState(() => _sendingCode = true);
    final error = await ref.read(authProvider.notifier).sendCode(_email.text);
    if (!mounted) return;
    setState(() => _sendingCode = false);
    if (error != null) {
      showAppToast(context, error);
      return;
    }
    startCodeCountdown(60);
    showAppToast(context, '验证码已发送，10 分钟内有效', tone: AppToastTone.success);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final emailError = validateEmail(_email.text);
    final codeError = _code.text.trim().isEmpty ? '请填写邮箱验证码' : null;
    if (emailError != null || codeError != null) {
      setState(() {
        _emailError = emailError;
        _codeError = codeError;
      });
      if (emailError != null) {
        _emailFocus.requestFocus();
      } else {
        _codeFocus.requestFocus();
      }
      return;
    }
    await ref.read(authProvider.notifier).login(_email.text, _code.text);
  }
}
