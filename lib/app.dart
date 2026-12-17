import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/app_config.dart';
import 'providers/auth_provider.dart';
import 'providers/bootstrap_provider.dart';
import 'providers/realtime_provider.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';
import 'theme/app_tokens.dart';

class SmartBottleApp extends ConsumerStatefulWidget {
  const SmartBottleApp({super.key});

  @override
  ConsumerState<SmartBottleApp> createState() => _SmartBottleAppState();
}

class _SmartBottleAppState extends ConsumerState<SmartBottleApp> {
  @override
  void initState() {
    super.initState();
    // 启动时刷新一次登录态：旧缓存里的 MQTT 凭证可能为空（mqtt=null），
    // 导致实时通道不连、页面不刷新；/app/auth/me 会下发最新 MQTT 凭证。
    Future.microtask(() {
      if (!mounted) return;
      ref.read(authProvider.notifier).refreshMe();
    });
  }

  @override
  Widget build(BuildContext context) {
    // 先建好登录态：router 的守卫与 API 客户端的 token 都依赖它。
    ref.watch(authProvider);
    ref.watch(bootstrapProvider);
    ref.watch(realtimeProvider);
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: AppConfig.appName,
      theme: AppTheme.journal(),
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
