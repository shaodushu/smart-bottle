import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/app_config.dart';
import '../../providers/auth_provider.dart';
import '../../providers/bootstrap_provider.dart';
import '../../router/route_paths.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_scaffold.dart';
import '../../widgets/app_toast.dart';
import 'auth_widgets.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  late final TextEditingController _email;
  late final TextEditingController _password;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _email = TextEditingController();
    _password = TextEditingController();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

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

    return PageScaffold(
      title: '登录',
      showBack: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 28),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          Text(
            AppConfig.appName,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          Text(
            '登录后只能看到自己绑定的设备与数据。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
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
                AuthField(
                  controller: _password,
                  label: '密码',
                  obscure: _obscure,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  onSubmitted: (_) => _submit(),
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
                if (auth.error != null) ...[
                  const SizedBox(height: 12),
                  AuthErrorBox(message: auth.error!),
                ],
                const SizedBox(height: 16),
                AppButton(
                  label: auth.busy ? '正在登录…' : '登录',
                  loading: auth.busy,
                  expand: true,
                  onPressed: auth.busy ? null : _submit,
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AuthLink(
                label: '注册新账号',
                onTap: () => context.push(RoutePaths.register),
              ),
              AuthLink(
                label: '忘记密码',
                onTap: () => context.push(RoutePaths.forgotPassword),
              ),
            ],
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
