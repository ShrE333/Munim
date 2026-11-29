import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Paytm-inspired brand palette used across the merchant app.
class AppColors {
  // Core Paytm brand
  static const navy = Color(0xFF012B72);
  static const navyDark = Color(0xFF001845);
  static const cyan = Color(0xFF00BAF2);
  static const cyanDark = Color(0xFF0095C8);
  static const skyTint = Color(0xFFE8F4FD);

  // Munim agent accent
  static const munim = Color(0xFF2B4EE6);
  static const munimGlow = Color(0xFF7BA6FF);
  static const gold = Color(0xFFFFC93C);

  // Semantic
  static const success = Color(0xFF17A673);
  static const successTint = Color(0xFFE6F7F1);
  static const warn = Color(0xFFF59E0B);
  static const warnTint = Color(0xFFFFF5E5);
  static const danger = Color(0xFFE03B3B);
  static const dangerTint = Color(0xFFFDECEC);

  // Neutrals
  static const ink = Color(0xFF0D1B35);
  static const inkSoft = Color(0xFF55617A);
  static const inkFaint = Color(0xFF8C97AE);
  static const line = Color(0xFFE3E8F0);
  static const canvas = Color(0xFFF4F7FB);
  static const surface = Colors.white;

  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navy, Color(0xFF0B47B5), cyan],
  );

  static const munimGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1B2E8F), munim, Color(0xFF32A6F2)],
  );
}

class AppTheme {
  static ThemeData build() {
    final base = ThemeData(useMaterial3: true, brightness: Brightness.light);
    return base.copyWith(
      scaffoldBackgroundColor: AppColors.canvas,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.navy,
        primary: AppColors.navy,
        secondary: AppColors.cyan,
        surface: AppColors.surface,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.navy,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: .1,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.line),
        ),
      ),
      dividerTheme: const DividerThemeData(color: AppColors.line, thickness: 1, space: 1),
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.ink,
        displayColor: AppColors.ink,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.navy,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.navy,
          minimumSize: const Size.fromHeight(50),
          side: const BorderSide(color: AppColors.navy, width: 1.4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.navy, width: 1.6),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
        contentTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: AppColors.skyTint,
        side: BorderSide.none,
        labelStyle: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.navy),
      ),
    );
  }
}

/// Shared spacing + shadow tokens.
class Tok {
  static const pad = 16.0;
  static const gap = 12.0;
  static const radius = 16.0;
  static List<BoxShadow> get soft => [
        BoxShadow(
          color: AppColors.navy.withValues(alpha: .07),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ];
  static List<BoxShadow> get lift => [
        BoxShadow(
          color: AppColors.navy.withValues(alpha: .14),
          blurRadius: 26,
          offset: const Offset(0, 10),
        ),
      ];
}
