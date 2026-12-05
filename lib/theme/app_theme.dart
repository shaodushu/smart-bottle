import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_design_mode.dart';
import 'app_tokens.dart';

class AppTheme {
  const AppTheme._();

  static ThemeData forMode(AppDesignMode mode) {
    final tokens = mode == AppDesignMode.vibe
        ? AppTokens.vibe
        : AppTokens.minimal;

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      splashFactory: NoSplash.splashFactory,
    );

    return base.copyWith(
      scaffoldBackgroundColor: tokens.screenBg,
      canvasColor: tokens.screenBg,
      dividerColor: tokens.line,
      extensions: [tokens],
      colorScheme: ColorScheme.light(
        primary: tokens.accent,
        onPrimary: tokens.accentInk,
        secondary: tokens.orange,
        onSecondary: Colors.white,
        surface: tokens.screenBg,
        onSurface: tokens.fg,
        error: tokens.bad,
        onError: Colors.white,
        outline: tokens.line,
        outlineVariant: tokens.line,
        surfaceContainerHighest: tokens.grayBg,
      ),
      textTheme: _textTheme(tokens),
      iconTheme: IconThemeData(color: tokens.fg),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: tokens.fg,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
      ),
      dividerTheme: DividerThemeData(
        color: tokens.line,
        thickness: 1,
        space: 1,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        },
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF1F2733),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.isMinimal ? 0 : 999),
        ),
      ),
    );
  }

  static TextTheme _textTheme(AppTokens tokens) {
    return TextTheme(
      displayLarge: TextStyle(
        color: tokens.fg,
        fontSize: 74,
        fontWeight: FontWeight.w800,
        letterSpacing: -2,
        height: 1,
      ),
      displayMedium: TextStyle(
        color: tokens.fg,
        fontSize: 44,
        fontWeight: FontWeight.w800,
        letterSpacing: -1,
        height: 1.05,
      ),
      displaySmall: TextStyle(
        color: tokens.fg,
        fontSize: 32,
        fontWeight: FontWeight.w800,
        height: 1.1,
      ),
      headlineLarge: TextStyle(
        color: tokens.fg,
        fontSize: 26,
        fontWeight: FontWeight.w800,
        height: 1.2,
      ),
      headlineMedium: TextStyle(
        color: tokens.fg,
        fontSize: 22,
        fontWeight: FontWeight.w800,
        height: 1.25,
      ),
      headlineSmall: TextStyle(
        color: tokens.fg,
        fontSize: 19,
        fontWeight: FontWeight.w800,
        height: 1.3,
      ),
      titleLarge: TextStyle(
        color: tokens.fg,
        fontSize: 18,
        fontWeight: FontWeight.w800,
        height: 1.3,
      ),
      titleMedium: TextStyle(
        color: tokens.fg,
        fontSize: 15.5,
        fontWeight: FontWeight.w800,
        height: 1.3,
      ),
      titleSmall: TextStyle(
        color: tokens.fg,
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        height: 1.35,
      ),
      bodyLarge: TextStyle(
        color: tokens.fg,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        height: 1.45,
      ),
      bodyMedium: TextStyle(
        color: tokens.fg,
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        height: 1.5,
      ),
      bodySmall: TextStyle(
        color: tokens.sub,
        fontSize: 11.5,
        fontWeight: FontWeight.w400,
        height: 1.6,
      ),
      labelLarge: TextStyle(
        color: tokens.fg,
        fontSize: 15,
        fontWeight: FontWeight.w700,
        height: 1.2,
      ),
      labelMedium: TextStyle(
        color: tokens.sub,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.2,
      ),
      labelSmall: TextStyle(
        color: tokens.sub,
        fontSize: 10.5,
        fontWeight: FontWeight.w500,
        height: 1.2,
      ),
    );
  }
}
