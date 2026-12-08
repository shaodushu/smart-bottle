import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/app_config.dart';
import 'providers/auth_provider.dart';
import 'providers/bootstrap_provider.dart';
import 'providers/realtime_provider.dart';
import 'providers/settings_provider.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';
import 'theme/app_tokens.dart';

class SmartBottleApp extends ConsumerWidget {
  const SmartBottleApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 先建好登录态：router 的守卫与 API 客户端的 token 都依赖它。
    ref.watch(authProvider);
    ref.watch(bootstrapProvider);
    ref.watch(realtimeProvider);
    final settings = ref.watch(settingsProvider);
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: AppConfig.appName,
      theme: AppTheme.forMode(settings.designMode),
      themeMode: ThemeMode.light,
      routerConfig: router,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        final tokens = context.tokens;
        final width = MediaQuery.sizeOf(context).width;
        final targetWidth = width > AppConfig.contentMaxWidth
            ? AppConfig.contentMaxWidth
            : width;
        return ColoredBox(
          color: tokens.appBg,
          child: Center(
            child: SizedBox(
              width: targetWidth,
              height: double.infinity,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        );
      },
    );
  }
}
