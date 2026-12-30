import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../providers/theme_provider.dart';
import 'design_system.dart';

/// BovaPlayer 应用主题
class AppTheme {
  static const Color buttonAccent = DesignSystem.brandPrimary;

  /// 根据 AppThemeMode 获取对应主题
  static ThemeData themeFor(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.light:
        return lightTheme;
      case AppThemeMode.dark:
        return darkTheme;
      case AppThemeMode.cyberpunk:
        return cyberpunkTheme;
      case AppThemeMode.sweetiePro:
        return sweetieProTheme;
    }
  }

  /// 浅色主题
  static ThemeData get lightTheme {
    return ThemeData(
      fontFamily: DesignSystem.fontFamily,
      fontFamilyFallback: DesignSystem.fontFallback,
      useMaterial3: true,
      splashFactory: NoSplash.splashFactory,
      brightness: Brightness.light,
      colorScheme: const ColorScheme.light(
        primary: buttonAccent,
        onPrimary: Colors.white,
        secondary: buttonAccent,
        onSecondary: Colors.white,
        error: DesignSystem.error,
        onError: Colors.white,
        surface: DesignSystem.neutral50,
        onSurface: DesignSystem.neutral900,
        onSurfaceVariant: DesignSystem.neutral600,
        outlineVariant: DesignSystem.neutral300,
        surfaceContainer: Colors.white,
        surfaceContainerHigh: Colors.white,
        surfaceContainerHighest: DesignSystem.neutral100,
      ),
      scaffoldBackgroundColor: DesignSystem.neutral50,
      appBarTheme: const AppBarTheme(
        elevation: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        foregroundColor: DesignSystem.neutral900,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        titleTextStyle: TextStyle(
          color: DesignSystem.neutral900,
          fontSize: DesignSystem.textLg,
          fontWeight: DesignSystem.weightSemibold,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
        ),
        shadowColor: DesignSystem.neutral900.withValues(alpha: 0.06),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusXl),
          ),
        ),
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          side: BorderSide(color: DesignSystem.neutral200),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: DesignSystem.neutral100,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          borderSide: BorderSide(
            color: buttonAccent,
            width: 2,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          borderSide: BorderSide(
            color: DesignSystem.error,
            width: 1,
          ),
        ),
        contentPadding: EdgeInsets.symmetric(
          horizontal: DesignSystem.space4,
          vertical: DesignSystem.space3,
        ),
        hintStyle: TextStyle(
          color: DesignSystem.neutral500,
          fontSize: DesignSystem.textBase,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: buttonAccent,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space6,
            vertical: DesignSystem.space4,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(DesignSystem.radiusFull),
            ),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightSemibold),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: buttonAccent,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space6,
            vertical: DesignSystem.space4,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(DesignSystem.radiusFull),
            ),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightSemibold),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: buttonAccent,
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space4,
            vertical: DesignSystem.space3,
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightMedium),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: DesignSystem.neutral900,
          backgroundColor: Colors.white,
          side: const BorderSide(
            color: DesignSystem.neutral300,
            width: 1.5,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space6,
            vertical: DesignSystem.space4,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(DesignSystem.radiusFull),
            ),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightMedium),
        ),
      ),
      iconTheme: const IconThemeData(
        color: DesignSystem.neutral700,
        size: 20,
      ),
      dividerTheme: const DividerThemeData(
        color: DesignSystem.neutral200,
        thickness: 1,
        space: 1,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: Colors.white,
        selectedItemColor: DesignSystem.brandPrimary,
        unselectedItemColor: DesignSystem.neutral500,
        selectedLabelStyle: TextStyle(
          fontSize: DesignSystem.textXs,
          fontWeight: DesignSystem.weightSemibold,
        ),
        unselectedLabelStyle: TextStyle(
          fontSize: DesignSystem.textXs,
          fontWeight: DesignSystem.weightMedium,
        ),
        elevation: 0,
      ),
      textTheme: DesignSystem.typography(
          DesignSystem.neutral900, DesignSystem.neutral600),
    );
  }

  // ============== 暗黑主题 ==============

  static const Color _darkSurface = Color(0xFF101012);
  static const Color _darkCard = Color(0xFF1C1C1E);
  static const Color _darkCardBorder = Color(0xFF38383A);
  static const Color _darkTextPrimary = Color(0xFFF5F5F7);
  static const Color _darkTextSecondary = Color(0xFFB5B5BC);
  static const Color _darkTextTertiary = Color(0xFF93939B);
  static const Color _darkAccent = Color(0xFFFF4766);
  static const Color _darkInputFill = Color(0xFF29292C);

  static ThemeData get darkTheme {
    return ThemeData(
      fontFamily: DesignSystem.fontFamily,
      fontFamilyFallback: DesignSystem.fontFallback,
      useMaterial3: true,
      splashFactory: NoSplash.splashFactory,
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: _darkAccent,
        onPrimary: _darkSurface,
        secondary: _darkAccent,
        onSecondary: _darkSurface,
        error: Color(0xFFEF4444),
        onError: Colors.white,
        surface: _darkSurface,
        onSurface: _darkTextPrimary,
        onSurfaceVariant: _darkTextSecondary,
        outlineVariant: _darkCardBorder,
        surfaceContainer: _darkCard,
        surfaceContainerHigh: _darkCard,
        surfaceContainerHighest: _darkCard,
      ),
      scaffoldBackgroundColor: _darkSurface,
      appBarTheme: const AppBarTheme(
        elevation: 0,
        backgroundColor: _darkSurface,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _darkTextPrimary,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        titleTextStyle: TextStyle(
          color: _darkTextPrimary,
          fontSize: DesignSystem.textLg,
          fontWeight: DesignSystem.weightSemibold,
        ),
      ),
      cardTheme: const CardThemeData(
        elevation: 0,
        color: _darkCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          side: BorderSide(color: _darkCardBorder, width: 1),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: _darkCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusXl),
          ),
          side: BorderSide(color: _darkCardBorder),
        ),
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: _darkCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          side: BorderSide(color: _darkCardBorder),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: _darkInputFill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          borderSide: BorderSide(color: _darkCardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          borderSide: BorderSide(color: _darkCardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          borderSide: BorderSide(color: _darkAccent, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          borderSide: BorderSide(color: Color(0xFFEF4444), width: 1),
        ),
        contentPadding: EdgeInsets.symmetric(
          horizontal: DesignSystem.space4,
          vertical: DesignSystem.space3,
        ),
        hintStyle: TextStyle(
          color: _darkTextTertiary,
          fontSize: DesignSystem.textBase,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: _darkAccent,
          foregroundColor: _darkSurface,
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space6,
            vertical: DesignSystem.space4,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(DesignSystem.radiusFull),
            ),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightSemibold),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: _darkAccent,
          foregroundColor: _darkSurface,
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space6,
            vertical: DesignSystem.space4,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(DesignSystem.radiusFull),
            ),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightSemibold),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: _darkAccent,
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space4,
            vertical: DesignSystem.space3,
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightMedium),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: _darkTextPrimary,
          backgroundColor: _darkCard,
          side: const BorderSide(color: _darkCardBorder, width: 1.5),
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space6,
            vertical: DesignSystem.space4,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(DesignSystem.radiusFull),
            ),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightMedium),
        ),
      ),
      iconTheme: const IconThemeData(
        color: _darkTextSecondary,
        size: 20,
      ),
      dividerTheme: const DividerThemeData(
        color: _darkCardBorder,
        thickness: 1,
        space: 1,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: _darkSurface,
        selectedItemColor: _darkAccent,
        unselectedItemColor: _darkTextTertiary,
        selectedLabelStyle: TextStyle(
          fontSize: DesignSystem.textXs,
          fontWeight: DesignSystem.weightSemibold,
        ),
        unselectedLabelStyle: TextStyle(
          fontSize: DesignSystem.textXs,
          fontWeight: DesignSystem.weightMedium,
        ),
        elevation: 0,
      ),
      textTheme: DesignSystem.typography(_darkTextPrimary, _darkTextSecondary),
    );
  }

  // ============== 赛博朋克 Pro 主题 ==============

  static const Color _cyberBg = Color(0xFF0A0A12);
  static const Color _cyberCard = Color(0xFF12121E);
  static const Color _cyberCardBorder = Color(0xFF1E1E35);
  static const Color _cyberNeon = Color(0xFF00F0FF); // 霓虹青
  static const Color _cyberPink = Color(0xFFFF2D7A); // 霓虹粉
  static const Color _cyberPurple = Color(0xFFA855F7); // 霓虹紫
  static const Color _cyberYellow = Color(0xFFFFE600); // 霓虹黄
  static const Color _cyberTextPrimary = Color(0xFFE8E8F0);
  static const Color _cyberTextSecondary = Color(0xFF8888A0);
  static const Color _cyberTextTertiary = Color(0xFF555570);
  static const Color _cyberInputFill = Color(0xFF16162A);

  // 赛博朋克主题公开颜色（供组件使用）
  static const Color cyberNeon = _cyberNeon;
  static const Color cyberPink = _cyberPink;
  static const Color cyberPurple = _cyberPurple;
  static const Color cyberYellow = _cyberYellow;
  static const Color cyberBg = _cyberBg;
  static const Color cyberCard = _cyberCard;
  static const Color cyberCardBorder = _cyberCardBorder;

  // ============== 小蜜 Pro 主题颜色 ==============
  static const Color _sweetieBg = Color(0xFFFFF6FA); // 奶油粉背景
  static const Color _sweetieCard = Color(0xFFFFFDFE); // 微暖白卡片
  static const Color _sweetieCardBorder = Color(0xFFFFD9E8); // 柔亮粉边框
  static const Color _sweetieHotPink = Color(0xFFFF4FAF); // 亮玫粉主色
  static const Color _sweetieSoftPink = Color(0xFFFFC2D9); // 云朵粉辅色
  static const Color _sweetiePeachGlow = Color(0xFFFFB86C); // 蜜桃高光色
  static const Color _sweetieTextPrimary = Color(0xFF452338); // 莓果棕主文字
  static const Color _sweetieTextSecondary = Color(0xFF8F5A74); // 柔莓副文字
  static const Color _sweetieTextTertiary = Color(0xFFC792AB); // 浅莓弱文字
  static const Color _sweetieInputFill = Color(0xFFFFF2F7); // 柔粉输入底

  // 小蜜主题公开颜色（供组件使用）
  static const Color sweetieHotPink = _sweetieHotPink;
  static const Color sweetieSoftPink = _sweetieSoftPink;
  static const Color sweetiePeachGlow = _sweetiePeachGlow;
  static const Color sweetieBg = _sweetieBg;
  static const Color sweetieCard = _sweetieCard;
  static const Color sweetieCardBorder = _sweetieCardBorder;

  static ThemeData get cyberpunkTheme {
    return ThemeData(
      fontFamily: DesignSystem.fontFamily,
      fontFamilyFallback: DesignSystem.fontFallback,
      useMaterial3: true,
      splashFactory: NoSplash.splashFactory,
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: _cyberNeon,
        onPrimary: _cyberBg,
        secondary: _cyberPink,
        onSecondary: Colors.white,
        tertiary: _cyberPurple,
        error: Color(0xFFFF4757),
        onError: Colors.white,
        surface: _cyberBg,
        onSurface: _cyberTextPrimary,
        onSurfaceVariant: _cyberTextSecondary,
        outlineVariant: _cyberCardBorder,
        surfaceContainer: _cyberCard,
        surfaceContainerHigh: _cyberCard,
        surfaceContainerHighest: _cyberCard,
      ),
      scaffoldBackgroundColor: _cyberBg,
      appBarTheme: const AppBarTheme(
        elevation: 0,
        backgroundColor: _cyberBg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _cyberTextPrimary,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        titleTextStyle: TextStyle(
          color: _cyberNeon,
          fontSize: DesignSystem.textLg,
          fontWeight: DesignSystem.weightBold,
          letterSpacing: 1.5,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: _cyberCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          side: BorderSide(
            color: _cyberNeon.withValues(alpha: 0.2),
            width: 1,
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: _cyberCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          side: BorderSide(
            color: _cyberNeon.withValues(alpha: 0.25),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: _cyberCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(
            Radius.circular(DesignSystem.radiusSm),
          ),
          side: BorderSide(
            color: _cyberNeon.withValues(alpha: 0.25),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: _cyberInputFill,
        border: OutlineInputBorder(
          borderRadius: const BorderRadius.all(
            Radius.circular(DesignSystem.radiusSm),
          ),
          borderSide: BorderSide(color: _cyberNeon.withValues(alpha: 0.3)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(
            Radius.circular(DesignSystem.radiusSm),
          ),
          borderSide: BorderSide(color: _cyberNeon.withValues(alpha: 0.2)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(
            Radius.circular(DesignSystem.radiusSm),
          ),
          borderSide: BorderSide(
            color: _cyberNeon.withValues(alpha: 0.8),
            width: 2,
          ),
        ),
        errorBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusSm),
          ),
          borderSide: BorderSide(color: _cyberPink, width: 1),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: DesignSystem.space4,
          vertical: DesignSystem.space3,
        ),
        hintStyle: const TextStyle(
          color: _cyberTextTertiary,
          fontSize: DesignSystem.textBase,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: _cyberNeon,
          foregroundColor: _cyberBg,
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space6,
            vertical: DesignSystem.space4,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(DesignSystem.radiusSm),
            ),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightBold),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: _cyberPink,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space6,
            vertical: DesignSystem.space4,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(DesignSystem.radiusSm),
            ),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightBold),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: _cyberNeon,
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space4,
            vertical: DesignSystem.space3,
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightMedium),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: _cyberNeon,
          backgroundColor: Colors.transparent,
          side: BorderSide(
            color: _cyberNeon.withValues(alpha: 0.6),
            width: 1.5,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space6,
            vertical: DesignSystem.space4,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(DesignSystem.radiusSm),
            ),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightMedium),
        ),
      ),
      iconTheme: const IconThemeData(
        color: _cyberTextSecondary,
        size: 20,
      ),
      dividerTheme: DividerThemeData(
        color: _cyberNeon.withValues(alpha: 0.15),
        thickness: 1,
        space: 1,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: _cyberBg,
        selectedItemColor: _cyberNeon,
        unselectedItemColor: _cyberTextTertiary,
        selectedLabelStyle: TextStyle(
          fontSize: DesignSystem.textXs,
          fontWeight: DesignSystem.weightBold,
          letterSpacing: 0.5,
        ),
        unselectedLabelStyle: TextStyle(
          fontSize: DesignSystem.textXs,
          fontWeight: DesignSystem.weightMedium,
        ),
        elevation: 0,
      ),
      textTheme:
          DesignSystem.typography(_cyberTextPrimary, _cyberTextSecondary),
    );
  }

  // ============== 小蜜 Pro 主题 ==============

  static ThemeData get sweetieProTheme {
    return ThemeData(
      fontFamily: DesignSystem.fontFamily,
      fontFamilyFallback: DesignSystem.fontFallback,
      useMaterial3: true,
      splashFactory: NoSplash.splashFactory,
      brightness: Brightness.light,
      colorScheme: const ColorScheme.light(
        primary: _sweetieHotPink,
        onPrimary: Colors.white,
        secondary: _sweetiePeachGlow,
        onSecondary: _sweetieTextPrimary,
        tertiary: _sweetieSoftPink,
        error: Color(0xFFFF4757),
        onError: Colors.white,
        surface: _sweetieBg,
        onSurface: _sweetieTextPrimary,
        onSurfaceVariant: _sweetieTextSecondary,
        outlineVariant: _sweetieCardBorder,
        surfaceContainer: _sweetieCard,
        surfaceContainerHigh: _sweetieCard,
        surfaceContainerHighest: _sweetieCard,
      ),
      scaffoldBackgroundColor: _sweetieBg,
      appBarTheme: const AppBarTheme(
        elevation: 0,
        backgroundColor: _sweetieBg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _sweetieTextPrimary,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        titleTextStyle: TextStyle(
          color: _sweetieHotPink,
          fontSize: DesignSystem.textLg,
          fontWeight: DesignSystem.weightBold,
          letterSpacing: 0.5,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: _sweetieCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          side: BorderSide(
            color: _sweetieHotPink.withValues(alpha: 0.18),
            width: 1,
          ),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: _sweetieCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusXl),
          ),
          side: BorderSide(color: _sweetieCardBorder),
        ),
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: _sweetieCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(DesignSystem.radiusMd),
          ),
          side: BorderSide(color: _sweetieCardBorder),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: _sweetieInputFill,
        border: OutlineInputBorder(
          borderRadius:
              const BorderRadius.all(Radius.circular(DesignSystem.radiusSm)),
          borderSide:
              BorderSide(color: _sweetieHotPink.withValues(alpha: 0.28)),
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius:
              BorderRadius.all(Radius.circular(DesignSystem.radiusSm)),
          borderSide: BorderSide(color: _sweetieCardBorder),
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius:
              BorderRadius.all(Radius.circular(DesignSystem.radiusSm)),
          borderSide: BorderSide(color: _sweetieHotPink, width: 2),
        ),
        errorBorder: const OutlineInputBorder(
          borderRadius:
              BorderRadius.all(Radius.circular(DesignSystem.radiusSm)),
          borderSide: BorderSide(color: Color(0xFFFF4757), width: 1),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: DesignSystem.space4,
          vertical: DesignSystem.space3,
        ),
        hintStyle: const TextStyle(
            color: _sweetieTextTertiary, fontSize: DesignSystem.textBase),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: _sweetieHotPink,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(
              horizontal: DesignSystem.space6, vertical: DesignSystem.space4),
          shape: const RoundedRectangleBorder(
            borderRadius:
                BorderRadius.all(Radius.circular(DesignSystem.radiusFull)),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightBold),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: _sweetieHotPink,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(
              horizontal: DesignSystem.space6, vertical: DesignSystem.space4),
          shape: const RoundedRectangleBorder(
            borderRadius:
                BorderRadius.all(Radius.circular(DesignSystem.radiusFull)),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightBold),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: _sweetieHotPink,
          padding: const EdgeInsets.symmetric(
              horizontal: DesignSystem.space4, vertical: DesignSystem.space3),
          textStyle: DesignSystem.buttonText(DesignSystem.weightMedium),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: _sweetieHotPink,
          backgroundColor: Colors.white,
          side: BorderSide(
              color: _sweetieHotPink.withValues(alpha: 0.55), width: 1.5),
          padding: const EdgeInsets.symmetric(
              horizontal: DesignSystem.space6, vertical: DesignSystem.space4),
          shape: const RoundedRectangleBorder(
            borderRadius:
                BorderRadius.all(Radius.circular(DesignSystem.radiusFull)),
          ),
          textStyle: DesignSystem.buttonText(DesignSystem.weightMedium),
        ),
      ),
      iconTheme: const IconThemeData(color: _sweetieTextSecondary, size: 20),
      dividerTheme: const DividerThemeData(
        color: _sweetieCardBorder,
        thickness: 1,
        space: 1,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: _sweetieCard,
        selectedItemColor: _sweetieHotPink,
        unselectedItemColor: _sweetieTextTertiary,
        selectedLabelStyle: TextStyle(
            fontSize: DesignSystem.textXs, fontWeight: DesignSystem.weightBold),
        unselectedLabelStyle: TextStyle(
            fontSize: DesignSystem.textXs,
            fontWeight: DesignSystem.weightMedium),
        elevation: 0,
      ),
      textTheme:
          DesignSystem.typography(_sweetieTextPrimary, _sweetieTextSecondary),
    );
  }
}
