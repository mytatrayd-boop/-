import 'package:material_ui/material_ui.dart';

/// ألوان DESIGN.md التي لا تغطيها ColorScheme.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.ayahBackground,
    required this.ayahBar,
    required this.warnBackground,
    required this.warnText,
    required this.secondaryText,
  });

  final Color ayahBackground;
  final Color ayahBar;
  final Color warnBackground;
  final Color warnText;
  final Color secondaryText;

  static const light = AppColors(
    ayahBackground: Color(0xFFE6F2EE),
    ayahBar: Color(0xFF0F5C4D),
    warnBackground: Color(0xFFFFF3D6),
    warnText: Color(0xFF5C3B00),
    secondaryText: Color(0xFF4F5A57),
  );
  static const dark = AppColors(
    ayahBackground: Color(0xFF1F3A34),
    ayahBar: Color(0xFF5FC9B0),
    warnBackground: Color(0xFF3A2E10),
    warnText: Color(0xFFFFD98A),
    secondaryText: Color(0xFFB5BDBA),
  );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) => this;
}

const uiFont = 'IBMPlexSansArabic';
const quranFont = 'AmiriQuran';

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final primary = dark ? const Color(0xFF5FC9B0) : const Color(0xFF0F5C4D);
  final onPrimary = dark ? const Color(0xFF0B2B24) : const Color(0xFFFFFFFF);
  final surface = dark ? const Color(0xFF1E2427) : const Color(0xFFFFFFFF);
  final text = dark ? const Color(0xFFECE8E1) : const Color(0xFF1B1F1E);
  final bg = dark ? const Color(0xFF14181A) : const Color(0xFFFAF7F2);
  final error = dark ? const Color(0xFFF2B8B5) : const Color(0xFFB3261E);
  final scheme = ColorScheme(
    brightness: b,
    primary: primary,
    onPrimary: onPrimary,
    secondary: primary,
    onSecondary: onPrimary,
    error: error,
    onError: dark ? const Color(0xFF601410) : const Color(0xFFFFFFFF),
    surface: surface,
    onSurface: text,
  );
  final shape12 = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    fontFamily: uiFont,
    extensions: [dark ? AppColors.dark : AppColors.light],
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: text,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: uiFont,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: text,
      ),
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        shape: shape12,
        textStyle: const TextStyle(
          fontFamily: uiFont,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        shape: shape12,
        side: BorderSide(color: primary, width: 1.5),
        textStyle: const TextStyle(
          fontFamily: uiFont,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}
