import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_tokens.dart';
import 'app_type.dart';

class AppTheme {
  const AppTheme._();

  /// 全站唯一主题：手绘手账风（纸张底 + 墨线 + 霞鹜文楷）。
  static ThemeData journal() {
    const tokens = AppTokens.ios;

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      splashFactory: NoSplash.splashFactory,
      fontFamily: AppFonts.hand,
    );

    return base.copyWith(
      scaffoldBackgroundColor: tokens.screenBg,
      canvasColor: tokens.screenBg,
      dividerColor: tokens.line,
      extensions: const [tokens],
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF2F6EA5),
        onPrimary: Color(0xFFFFFFFF),
        secondary: Color(0xFFC97B1E),
        onSecondary: Color(0xFFFFFFFF),
        surface: Color(0xFFF7F1E3),
        onSurface: Color(0xFF2B2620),
        error: Color(0xFFC2453A),
        onError: Color(0xFFFFFFFF),
        outline: Color(0xFFD9CEB8),
        outlineVariant: Color(0xFFD9CEB8),
        surfaceContainerHighest: Color(0xFFEFE7D6),
      ),
      textTheme: _textTheme(
        tokens,
      ).apply(fontFamily: AppFonts.hand, fontFamilyFallback: AppFonts.fallback),
      iconTheme: const IconThemeData(color: Color(0xFF2B2620)),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF7F1E3),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: Color(0xFF2B2620),
        systemOverlayStyle: SystemUiOverlayStyle.dark,
      ),
      dividerTheme: const DividerThemeData(
        color: Color(0xFFD9CEB8),
        thickness: 1,
        space: 1,
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: Color(0xFF2F6EA5),
        selectionColor: Color(0x332F6EA5),
        selectionHandleColor: Color(0xFF2F6EA5),
      ),
      cupertinoOverrideTheme: const CupertinoThemeData(
        primaryColor: Color(0xFF2F6EA5),
        scaffoldBackgroundColor: Color(0xFFF7F1E3),
        barBackgroundColor: Color(0xFFF7F1E3),
        textTheme: CupertinoTextThemeData(
          primaryColor: Color(0xFF2F6EA5),
          textStyle: TextStyle(
            inherit: false,
            fontFamily: AppFonts.hand,
            fontSize: 16,
            color: Color(0xFF2B2620),
            decoration: TextDecoration.none,
          ),
          actionTextStyle: TextStyle(
            inherit: false,
            fontFamily: AppFonts.hand,
            fontSize: 17,
            color: Color(0xFF2F6EA5),
            decoration: TextDecoration.none,
          ),
          navActionTextStyle: TextStyle(
            inherit: false,
            fontFamily: AppFonts.hand,
            fontSize: 17,
            color: Color(0xFF2F6EA5),
            decoration: TextDecoration.none,
          ),
          navLargeTitleTextStyle: TextStyle(
            inherit: false,
            fontFamily: AppFonts.hand,
            fontSize: 32,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.4,
            color: Color(0xFF2B2620),
            decoration: TextDecoration.none,
          ),
          navTitleTextStyle: TextStyle(
            inherit: false,
            fontFamily: AppFonts.hand,
            fontSize: 17,
            fontWeight: FontWeight.w500,
            color: Color(0xFF2B2620),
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
        backgroundColor: const Color(0xFF2B2620),
        contentTextStyle: AppType.navTitle.copyWith(
          fontSize: 14,
          color: const Color(0xFFFFFCF4),
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    );
  }

  static TextTheme _textTheme(AppTokens tokens) {
    return TextTheme(
      displayLarge: AppType.largeTitle.copyWith(color: tokens.fg),
      displayMedium: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 27,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.3,
        height: 1.18,
        color: tokens.fg,
      ),
      displaySmall: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 22,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.2,
        height: 1.22,
        color: tokens.fg,
      ),
      headlineLarge: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 20,
        fontWeight: FontWeight.w500,
        height: 1.3,
        color: tokens.fg,
      ),
      headlineMedium: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 17,
        fontWeight: FontWeight.w500,
        height: 1.3,
        color: tokens.fg,
      ),
      headlineSmall: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 16,
        fontWeight: FontWeight.w500,
        height: 1.35,
        color: tokens.fg,
      ),
      titleLarge: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 17,
        fontWeight: FontWeight.w500,
        height: 1.3,
        color: tokens.fg,
      ),
      titleMedium: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        height: 1.35,
        color: tokens.fg,
      ),
      titleSmall: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 14,
        fontWeight: FontWeight.w500,
        height: 1.35,
        color: tokens.fg,
      ),
      bodyLarge: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: tokens.fg,
      ),
      bodyMedium: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: tokens.fg,
      ),
      bodySmall: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 13,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: tokens.sub,
      ),
      labelLarge: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 16,
        fontWeight: FontWeight.w500,
        height: 1.2,
        color: tokens.fg,
      ),
      labelMedium: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.2,
        color: tokens.sub,
      ),
      labelSmall: TextStyle(
        fontFamily: AppFonts.hand,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        height: 1.2,
        color: tokens.sub,
      ),
    );
  }
}
