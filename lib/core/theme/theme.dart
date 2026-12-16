import 'dart:ui';
import 'package:flutter/material.dart';

import 'theme_controller.dart';

class AppColors {
  static bool get _isDark => ThemeController.instance.isDark;

  // Dynamic Surface & Border Palette (Dark Obsidian <-> Crisp Light Porcelain)
  static Color get background =>
      _isDark ? const Color(0xFF080C14) : const Color(0xFFF1F5F9);
  static Color get surface =>
      _isDark ? const Color(0xFF0F1726) : const Color(0xFFFFFFFF);
  static Color get surfaceElevated =>
      _isDark ? const Color(0xFF162032) : const Color(0xFFE7EDF6);
  static Color get surfaceHighlight =>
      _isDark ? const Color(0xFF261D42) : const Color(0xFFEDE9FE);
  static Color get cardBg =>
      _isDark ? const Color(0xFF0F1726) : const Color(0xFFFFFFFF);

  // Frosted borders & glass fills
  static Color get border =>
      _isDark ? const Color(0xFF1E2A42) : const Color(0xFFCBD5E1);
  static Color get borderSubtle =>
      _isDark ? const Color(0xFF162035) : const Color(0xFFE2E8F0);
  static Color get borderGlass =>
      _isDark ? const Color(0x2AFFFFFF) : const Color(0x220F172A);
  static const Color borderGlow = Color(0xFF8B5CF6);
  static Color get glassFill =>
      _isDark ? const Color(0xCC0F1726) : const Color(0xDDFFFFFF);
  static Color get glassFillHeavy =>
      _isDark ? const Color(0xEE0F1726) : const Color(0xF5FFFFFF);

  // Accents (Refined for crisp contrast across both light & dark)
  static const Color okumPurple = Color(0xFF8B5CF6); // Okum Primary / GNRE
  static const Color okumPurpleLight = Color(0xFFA78BFA);
  static const Color indigo = Color(0xFF818CF8); // NUST Academics
  static const Color mint = Color(0xFF10B981); // Emerald Mint
  static const Color emerald = Color(0xFF10B981); // Federal Reserve
  static const Color cyan = Color(0xFF0EA5E9); // Ocean Cyan / MShare
  static const Color amber = Color(0xFFF59E0B); // Warm Amber / PrintCraft
  static const Color gold = Color(0xFFF59E0B); // Warm Gold (legible on light & dark)
  static const Color rose = Color(0xFFF43F5E); // Crisp Rose
  static const Color pink = Color(0xFFF472B6); // Neon Pink

  // Compatibility aliases
  static const Color primary = okumPurple;
  static const Color primaryLight = okumPurpleLight;
  static const Color secondary = mint;
  static const Color error = rose;
  static const Color success = emerald;
  static const Color warning = amber;

  // Text
  static Color get textPrimary =>
      _isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
  static Color get textSecondary =>
      _isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
  static Color get textMuted =>
      _isDark ? const Color(0xFF64748B) : const Color(0xFF64748B);
}

/// Reusable frosted glass container with optional GPU backdrop blur.
/// Set `useBlur: false` for scrolling cards & high-density tiles to maintain locked 120 FPS.
class FrostedGlass extends StatelessWidget {
  final Widget child;
  final double blur;
  final BorderRadius? borderRadius;
  final Color? color;
  final Border? border;
  final List<BoxShadow>? boxShadow;
  final EdgeInsetsGeometry? padding;
  final bool useBlur;

  const FrostedGlass({
    super.key,
    required this.child,
    this.blur = 16.0,
    this.borderRadius,
    this.color,
    this.border,
    this.boxShadow,
    this.padding,
    this.useBlur = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = ThemeController.instance.isDark;
    final r = borderRadius ?? BorderRadius.circular(18);
    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? AppColors.glassFill,
        borderRadius: r,
        border: border ??
            Border.all(
              color: (isDark ? Colors.white : const Color(0xFF0F172A))
                  .withValues(alpha: isDark ? 0.12 : 0.08),
              width: 1.0,
            ),
      ),
      child: child,
    );

    if (!useBlur || blur <= 0) {
      return Container(
        decoration: BoxDecoration(
          borderRadius: r,
          boxShadow: boxShadow ??
              [
                BoxShadow(
                  color: Color(isDark ? 0x28000000 : 0x120F172A),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
        ),
        child: ClipRRect(
          borderRadius: r,
          child: inner,
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: boxShadow ??
            [
              BoxShadow(
                color: Color(isDark ? 0x33000000 : 0x160F172A),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: inner,
        ),
      ),
    );
  }
}

class AppTheme {
  /// Light Theme with Frosted Glass accents
  static ThemeData get lightTheme {
    const lightBg = Color(0xFFF1F5F9);
    const lightSurface = Color(0xFFFFFFFF);
    const lightElevated = Color(0xFFE7EDF6);
    const lightBorder = Color(0xFFCBD5E1);
    const lightText = Color(0xFF0F172A);
    const lightMuted = Color(0xFF64748B);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: lightBg,
      primaryColor: AppColors.okumPurple,
      colorScheme: const ColorScheme.light(
        primary: AppColors.okumPurple,
        secondary: AppColors.mint,
        surface: lightSurface,
        error: AppColors.rose,
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        onSurface: lightText,
        onError: Colors.white,
      ),
      cardTheme: CardThemeData(
        color: lightSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: lightBorder, width: 1),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: lightText,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        iconTheme: IconThemeData(color: lightText),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: lightElevated,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: lightBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: lightBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.okumPurple, width: 1.5),
        ),
        hintStyle: const TextStyle(color: lightMuted, fontSize: 13),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.okumPurple,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: lightSurface.withValues(alpha: 0.90),
        indicatorColor: AppColors.mint.withValues(alpha: 0.15),
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.mint,
            );
          }
          return const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.normal,
            color: lightMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: AppColors.mint);
          }
          return const IconThemeData(color: lightMuted);
        }),
      ),
    );
  }

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF080C14),
      primaryColor: AppColors.okumPurple,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.okumPurple,
        secondary: AppColors.mint,
        surface: Color(0xFF0F1726),
        error: AppColors.rose,
        onPrimary: Colors.white,
        onSecondary: Color(0xFF080C14),
        onSurface: Color(0xFFF8FAFC),
        onError: Colors.white,
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF0D1424),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFF1E2A42), width: 1),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: Color(0xFFF8FAFC),
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        iconTheme: IconThemeData(color: Color(0xFFF8FAFC)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF131B2E),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF1E2A42)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF1E2A42)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.okumPurple, width: 1.5),
        ),
        hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.okumPurple,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

class VaultTheme {
  // Brand Palette aliases (dynamic surface/text tokens for light & dark support)
  static Color get background => AppColors.background;
  static Color get surface => AppColors.surface;
  static Color get surfaceElevated => AppColors.surfaceElevated;
  static Color get surfaceHighlight => AppColors.surfaceHighlight;

  static const Color emerald = AppColors.emerald;
  static const Color emeraldDark = Color(0xFF047857);
  static const Color emeraldLight = Color(0xFF34D399);

  static const Color gold = AppColors.amber;
  static const Color goldLight = Color(0xFFFBBF24);

  static const Color blue = Color(0xFF2563EB);
  static const Color purple = AppColors.okumPurple;
  static const Color danger = AppColors.rose;
  static const Color warning = AppColors.amber;

  static Color get textPrimary => AppColors.textPrimary;
  static Color get textSecondary => AppColors.textSecondary;
  static Color get textMuted => AppColors.textMuted;
  static Color get border => AppColors.border;
  static Color get borderLight =>
      ThemeController.instance.isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

  static ThemeData get lightTheme => AppTheme.lightTheme;
  static ThemeData get darkTheme => AppTheme.darkTheme;
}
