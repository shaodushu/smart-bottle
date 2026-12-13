import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_tokens.dart';
import 'app_type.dart';

class AppTheme {
  const AppTheme._();

  /// 全站唯一主题：Apple/iOS 风格。
  static ThemeData ios() {
    const tokens = AppTokens.ios;

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      splashFactory: NoSplash.splashFactory,
      fontFamily: null,
    );

    return base.copyWith(
      scaffoldBackgroundColor: tokens.screenBg,
      canvasColor: tokens.screenBg,
      dividerColor: tokens.line,
      extensions: const [tokens],
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF007AFF),
        onPrimary: Color(0xFFFFFFFF),
        secondary: Color(0xFFFF9500),
        onSecondary: Color(0xFFFFFFFF),
        surface: Color(0xFFF2F2F7),
        onSurface: Color(0xFF000000),
        error: Color(0xFFFF3B30),
        onError: Color(0xFFFFFFFF),
        outline: Color(0xFFE3E3E8),
        outlineVariant: Color(0xFFE3E3E8),
        surfaceContainerHighest: Color(0xFFF2F2F7),
      ),
      textTheme: _textTheme(tokens),
      iconTheme: const IconThemeData(color: Color(0xFF000000)),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF2F2F7),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: Color(0xFF000000),
        systemOverlayStyle: SystemUiOverlayStyle.dark,
      ),
      dividerTheme: const DividerThemeData(
        color: Color(0xFFE3E3E8),
        thickness: 1,
        space: 1,
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: Color(0xFF007AFF),
        selectionColor: Color(0x33007AFF),
        selectionHandleColor: Color(0xFF007AFF),
      ),
      cupertinoOverrideTheme: const CupertinoThemeData(
        primaryColor: Color(0xFF007AFF),
        textTheme: CupertinoTextThemeData(
          textStyle: TextStyle(
            fontSize: 16,
            color: Color(0xFF000000),
            decoration: TextDecoration.none,
          ),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        },
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF1F2733),
        contentTextStyle: AppType.navTitle.copyWith(
          fontSize: 14,
          color: Colors.white,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    );
  }

  static TextTheme _textTheme(AppTokens tokens) {
    return TextTheme(
      displayLarge: AppType.largeTitle.copyWith(color: tokens.fg),
      displayMedium: const TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        height: 1.15,
        color: Colors.black,
      ).copyWith(color: tokens.fg),
      displaySmall: const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        height: 1.2,
        color: Colors.black,
      ).copyWith(color: tokens.fg),
      headlineLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: tokens.fg,
      ),
      headlineMedium: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: tokens.fg,
      ),
      headlineSmall: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: tokens.fg,
      ),
      titleLarge: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: tokens.fg,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: tokens.fg,
      ),
      titleSmall: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: tokens.fg,
      ),
      bodyLarge: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: tokens.fg,
      ),
      bodyMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: tokens.fg,
      ),
      bodySmall: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: tokens.sub,
      ),
      labelLarge: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: tokens.fg,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.2,
        color: tokens.sub,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        height: 1.2,
        color: tokens.sub,
      ),
    );
  }
}
