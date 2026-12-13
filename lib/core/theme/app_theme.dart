import 'package:flutter/material.dart';

/// Semantic colour roles shared by status tags, priority badges and metric tiles.
enum StatusTone { neutral, info, warning, success, danger }

@immutable
class ToneColors {
  const ToneColors({required this.fg, required this.bg});
  final Color fg;
  final Color bg;
}

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.neutral,
    required this.info,
    required this.warning,
    required this.success,
    required this.danger,
    required this.border,
    required this.mutedText,
  });

  final ToneColors neutral;
  final ToneColors info;
  final ToneColors warning;
  final ToneColors success;
  final ToneColors danger;
  final Color border;
  final Color mutedText;

  ToneColors tone(StatusTone tone) => switch (tone) {
    StatusTone.neutral => neutral,
    StatusTone.info => info,
    StatusTone.warning => warning,
    StatusTone.success => success,
    StatusTone.danger => danger,
  };

  static const light = AppColors(
    neutral: ToneColors(fg: Color(0xFF4B5957), bg: Color(0xFFECF0EF)),
    info: ToneColors(fg: Color(0xFF0B5FA5), bg: Color(0xFFE3F0FB)),
    warning: ToneColors(fg: Color(0xFF8A5A08), bg: Color(0xFFFFF0D6)),
    success: ToneColors(fg: Color(0xFF1E6B3E), bg: Color(0xFFE2F4E8)),
    danger: ToneColors(fg: Color(0xFFB3261E), bg: Color(0xFFFDE8E6)),
    border: Color(0xFFE2E9E7),
    mutedText: Color(0xFF5E6D6A),
  );

  static const dark = AppColors(
    neutral: ToneColors(fg: Color(0xFFC3CECC), bg: Color(0xFF2A3331)),
    info: ToneColors(fg: Color(0xFF9CCBFA), bg: Color(0xFF14324D)),
    warning: ToneColors(fg: Color(0xFFF3C77A), bg: Color(0xFF3F2E0E)),
    success: ToneColors(fg: Color(0xFF8FDBA9), bg: Color(0xFF163A25)),
    danger: ToneColors(fg: Color(0xFFF5A7A1), bg: Color(0xFF4A1A17)),
    border: Color(0xFF2F3A38),
    mutedText: Color(0xFF9BAAA7),
  );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) =>
      other is AppColors && t >= 0.5 ? other : this;
}

extension AppColorsContext on BuildContext {
  AppColors get appColors =>
      Theme.of(this).extension<AppColors>() ?? AppColors.light;
}

class AppTheme {
  const AppTheme._();

  static const Color brand = Color(0xFF087E78);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final scheme = ColorScheme.fromSeed(
      seedColor: brand,
      brightness: brightness,
    );
    final colors = isLight ? AppColors.light : AppColors.dark;
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    final radius = BorderRadius.circular(10);
    final surface = isLight ? Colors.white : scheme.surfaceContainer;

    final text = base.textTheme.copyWith(
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      titleSmall: base.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      labelLarge: base.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.4),
    );

    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: isLight
          ? const Color(0xFFF5F8F7)
          : scheme.surface,
      extensions: [colors],
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: colors.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: radius),
        filled: true,
        fillColor: isLight ? Colors.white : scheme.surfaceContainerHigh,
      ),
      chipTheme: ChipThemeData(side: BorderSide(color: colors.border)),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surface,
        indicatorColor: scheme.secondaryContainer,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
