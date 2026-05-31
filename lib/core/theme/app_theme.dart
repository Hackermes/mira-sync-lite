import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// ─────────────────────────────────────────
/// Mira Sync Lite — Phase 3 Design System
/// ─────────────────────────────────────────
class AppTheme {
  AppTheme._();

  // ─── Accent & Brand (Dynamic) ──────────────────────
  static Color get accent => _accentColor;
  static Color _accentColor = const Color(0xFF7C6BFF);
  
  static set accent(Color c) {
    _accentColor = c;
  }

  static Color get accentDim {
    final hsl = HSLColor.fromColor(_accentColor);
    return hsl.withLightness((hsl.lightness - 0.1).clamp(0.0, 1.0)).toColor();
  }

  static Color get accentGlow {
    final hsl = HSLColor.fromColor(_accentColor);
    return hsl.withLightness((hsl.lightness + 0.1).clamp(0.0, 1.0)).toColor();
  }

  static Color get accentSurface {
    final hsl = HSLColor.fromColor(_accentColor);
    return hsl.withLightness(0.08).withSaturation(0.2).toColor();
  }

  // ─── Dark Backgrounds ────────────────────
  static const Color bgDark0   = Color(0xFF050505);
  static const Color bgDark1   = Color(0xFF0B0B0F);
  static const Color bgDark2   = Color(0xFF101114);
  static const Color cardDark  = Color(0xFF16161A);
  static const Color cardDark2 = Color(0xFF1C1C22);
  static const Color borderDark= Color(0xFF252530);

  // ─── Light Backgrounds ───────────────────
  static const Color bgLight0   = Color(0xFFF7F8FA);
  static const Color bgLight1   = Color(0xFFFFFFFF);
  static const Color cardLight  = Color(0xFFFFFFFF);
  static const Color cardLight2 = Color(0xFFF2F3F7);
  static const Color borderLight= Color(0xFFE4E5ED);

  // ─── Text / On-Surface ───────────────────
  static const Color textDark       = Color(0xFFECECF1);
  static const Color textDarkMuted  = Color(0xFF8888A0);
  static const Color textLight      = Color(0xFF0E0E18);
  static const Color textLightMuted = Color(0xFF6B6B85);

  // ─── Semantic Colors ─────────────────────
  static const Color successGreen    = Color(0xFF22D3A5);
  static const Color warningAmber    = Color(0xFFF59E0B);
  static const Color errorRed        = Color(0xFFFF4D6A);
  static const Color connectingBlue  = Color(0xFF38BDF8);
  static const Color pairingPurple   = Color(0xFFB57BEE);

  // ─── Spacing Scale ───────────────────────
  static const double sp2  = 2;
  static const double sp4  = 4;
  static const double sp8  = 8;
  static const double sp12 = 12;
  static const double sp16 = 16;
  static const double sp20 = 20;
  static const double sp24 = 24;
  static const double sp32 = 32;
  static const double sp40 = 40;
  static const double sp48 = 48;

  // ─── Border Radius ────────────────────────
  static const double r8  = 8;
  static const double r12 = 12;
  static const double r16 = 16;
  static const double r20 = 20;
  static const double r24 = 24;
  static const double r32 = 32;

  // ─── Elevation Shadows ───────────────────
  static List<BoxShadow> shadowDark(Color base) => [
    BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 8)),
    BoxShadow(color: base.withValues(alpha: 0.08), blurRadius: 40, offset: const Offset(0, 0)),
  ];

  static List<BoxShadow> shadowLight(Color base) => [
    BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 20, offset: const Offset(0, 6)),
    BoxShadow(color: base.withValues(alpha: 0.06), blurRadius: 32, offset: const Offset(0, 0)),
  ];

  static List<BoxShadow> glowShadow(Color color) => [
    BoxShadow(color: color.withValues(alpha: 0.30), blurRadius: 28, offset: const Offset(0, 0)),
    BoxShadow(color: color.withValues(alpha: 0.12), blurRadius: 60, offset: const Offset(0, 0)),
  ];

  // ─── Text Themes ─────────────────────────
  static TextTheme _buildTextTheme(TextTheme base, Color body, Color muted) {
    return GoogleFonts.outfitTextTheme(base).copyWith(
      displayLarge: GoogleFonts.outfit(fontSize: 57, fontWeight: FontWeight.w800, color: body, letterSpacing: -1.5),
      displayMedium: GoogleFonts.outfit(fontSize: 45, fontWeight: FontWeight.w700, color: body, letterSpacing: -1.0),
      displaySmall: GoogleFonts.outfit(fontSize: 36, fontWeight: FontWeight.w700, color: body, letterSpacing: -0.5),
      headlineLarge: GoogleFonts.outfit(fontSize: 28, fontWeight: FontWeight.w700, color: body),
      headlineMedium: GoogleFonts.outfit(fontSize: 24, fontWeight: FontWeight.w600, color: body),
      headlineSmall: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w600, color: body),
      titleLarge: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.w600, color: body),
      titleMedium: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w500, color: body),
      titleSmall: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w500, color: body),
      bodyLarge: GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.w400, color: body),
      bodyMedium: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w400, color: muted),
      bodySmall: GoogleFonts.outfit(fontSize: 12, fontWeight: FontWeight.w400, color: muted),
      labelLarge: GoogleFonts.outfit(fontSize: 13, fontWeight: FontWeight.w600, color: body, letterSpacing: 0.3),
      labelMedium: GoogleFonts.outfit(fontSize: 11, fontWeight: FontWeight.w600, color: muted, letterSpacing: 0.5),
      labelSmall: GoogleFonts.outfit(fontSize: 10, fontWeight: FontWeight.w700, color: muted, letterSpacing: 1.0),
    );
  }

  // ─── Static Theme Getters (Backwards Compatibility) ──────
  static ThemeData get darkTheme => buildTheme(isDark: true, accentColor: _accentColor);
  static ThemeData get lightTheme => buildTheme(isDark: false, accentColor: _accentColor);

  // ─── Dynamic Theme Builder ──────────────────────────────
  static ThemeData buildTheme({required bool isDark, required Color accentColor}) {
    final hsl = HSLColor.fromColor(accentColor);
    final accentDimColor = hsl.withLightness((hsl.lightness - 0.1).clamp(0.0, 1.0)).toColor();
    final accentGlowColor = hsl.withLightness((hsl.lightness + 0.1).clamp(0.0, 1.0)).toColor();
    final accentSurfaceColor = isDark 
        ? hsl.withLightness(0.08).withSaturation(0.2).toColor()
        : hsl.withLightness(0.92).withSaturation(0.2).toColor();

    if (isDark) {
      final base = ThemeData.dark(useMaterial3: true);
      return base.copyWith(
        scaffoldBackgroundColor: bgDark1,
        colorScheme: ColorScheme.dark(
          primary: accentColor,
          onPrimary: Colors.white,
          primaryContainer: accentSurfaceColor,
          secondary: accentGlowColor,
          tertiary: connectingBlue,
          surface: cardDark,
          surfaceContainerHighest: cardDark2,
          onSurface: textDark,
          onSurfaceVariant: textDarkMuted,
          outline: borderDark,
          error: errorRed,
          onError: Colors.white,
        ),
        textTheme: _buildTextTheme(base.textTheme, textDark, textDarkMuted),
        cardTheme: CardThemeData(
          color: cardDark,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(r20),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.06), width: 1),
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: bgDark1,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          surfaceTintColor: Colors.transparent,
        ),
        navigationRailTheme: NavigationRailThemeData(
          backgroundColor: bgDark0,
          indicatorColor: accentSurfaceColor,
          selectedIconTheme: IconThemeData(color: accentGlowColor),
          unselectedIconTheme: const IconThemeData(color: textDarkMuted),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? Colors.white : textDarkMuted),
          trackColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? accentColor : cardDark2),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: cardDark2,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(r12),
            borderSide: BorderSide(color: borderDark),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(r12),
            borderSide: BorderSide(color: borderDark),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(r12),
            borderSide: BorderSide(color: accentColor, width: 1.5),
          ),
          labelStyle: GoogleFonts.outfit(color: textDarkMuted, fontSize: 14),
          hintStyle: GoogleFonts.outfit(color: textDarkMuted.withValues(alpha: 0.5), fontSize: 14),
          contentPadding: const EdgeInsets.symmetric(horizontal: sp16, vertical: sp14),
        ),
        dividerTheme: DividerThemeData(
          color: borderDark,
          thickness: 1,
          space: 0,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: accentColor,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: sp20, vertical: sp14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r12)),
            textStyle: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: accentColor,
            side: BorderSide(color: accentColor.withValues(alpha: 0.4)),
            padding: const EdgeInsets.symmetric(horizontal: sp20, vertical: sp14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r12)),
            textStyle: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
      );
    } else {
      final base = ThemeData.light(useMaterial3: true);
      return base.copyWith(
        scaffoldBackgroundColor: bgLight0,
        colorScheme: ColorScheme.light(
          primary: accentColor,
          onPrimary: Colors.white,
          primaryContainer: accentSurfaceColor,
          secondary: accentDimColor,
          tertiary: connectingBlue,
          surface: cardLight,
          surfaceContainerHighest: cardLight2,
          onSurface: textLight,
          onSurfaceVariant: textLightMuted,
          outline: borderLight,
          error: errorRed,
          onError: Colors.white,
        ),
        textTheme: _buildTextTheme(base.textTheme, textLight, textLightMuted),
        cardTheme: CardThemeData(
          color: cardLight,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(r20),
            side: BorderSide(color: Colors.black.withValues(alpha: 0.05), width: 1),
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: bgLight0,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          surfaceTintColor: Colors.transparent,
        ),
        navigationRailTheme: NavigationRailThemeData(
          backgroundColor: bgLight1,
          indicatorColor: accentSurfaceColor,
          selectedIconTheme: IconThemeData(color: accentDimColor),
          unselectedIconTheme: const IconThemeData(color: textLightMuted),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? Colors.white : textLightMuted),
          trackColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? accentColor : cardLight2),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: cardLight2,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(r12),
            borderSide: BorderSide(color: borderLight),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(r12),
            borderSide: BorderSide(color: borderLight),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(r12),
            borderSide: BorderSide(color: accentColor, width: 1.5),
          ),
          labelStyle: GoogleFonts.outfit(color: textLightMuted, fontSize: 14),
          hintStyle: GoogleFonts.outfit(color: textLightMuted.withValues(alpha: 0.5), fontSize: 14),
          contentPadding: const EdgeInsets.symmetric(horizontal: sp16, vertical: sp14),
        ),
        dividerTheme: DividerThemeData(
          color: borderLight,
          thickness: 1,
          space: 0,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: accentColor,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: sp20, vertical: sp14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r12)),
            textStyle: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: accentColor,
            side: BorderSide(color: accentColor.withValues(alpha: 0.4)),
            padding: const EdgeInsets.symmetric(horizontal: sp20, vertical: sp14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r12)),
            textStyle: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
      );
    }
  }

  // ─── Helpers ─────────────────────────────
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;
}

const double sp14 = 14.0;
