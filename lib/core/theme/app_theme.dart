import 'package:flutter/material.dart';

/// Shared spacing, radius, and elevation tokens for app surfaces.
abstract final class AppSpacing {
  static const xSmall = 4.0;
  static const small = 8.0;
  static const medium = 12.0;
  static const large = 16.0;
  static const xLarge = 24.0;
  static const page = 32.0;
}

abstract final class AppRadii {
  static const small = 8.0;
  static const medium = 12.0;
  static const large = 16.0;
  static const panel = 20.0;
  static const pill = 999.0;
}

abstract final class AppElevation {
  static const card = 1.0;
  static const dialog = 8.0;
}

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
    neutral: ToneColors(fg: Color(0xFF47586B), bg: Color(0xFFEBF1F7)),
    info: ToneColors(fg: Color(0xFF075CA8), bg: Color(0xFFE3F1FF)),
    warning: ToneColors(fg: Color(0xFF8A5A08), bg: Color(0xFFFFF1D6)),
    success: ToneColors(fg: Color(0xFF156339), bg: Color(0xFFE3F5EA)),
    danger: ToneColors(fg: Color(0xFFB3261E), bg: Color(0xFFFDE8E6)),
    border: Color(0xFFDCE6F2),
    mutedText: Color(0xFF53677B),
  );

  static const dark = AppColors(
    neutral: ToneColors(fg: Color(0xFFC4D0DE), bg: Color(0xFF283747)),
    info: ToneColors(fg: Color(0xFF9CCBFA), bg: Color(0xFF14324D)),
    warning: ToneColors(fg: Color(0xFFF3C77A), bg: Color(0xFF3F2E0E)),
    success: ToneColors(fg: Color(0xFF8FDBA9), bg: Color(0xFF163A25)),
    danger: ToneColors(fg: Color(0xFFF5A7A1), bg: Color(0xFF4A1A17)),
    border: Color(0xFF334659),
    mutedText: Color(0xFFA7B6C5),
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

  static const Color navy = Color(0xFF102A43);
  static const Color brand = Color(0xFF1976D2);
  static const Color cyan = Color(0xFF42A5F5);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final scheme = ColorScheme.fromSeed(
      seedColor: brand,
      brightness: brightness,
      primary: isLight ? navy : const Color(0xFF8CC8FF),
      secondary: isLight ? brand : const Color(0xFF66B3FF),
    );
    final colors = isLight ? AppColors.light : AppColors.dark;
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    final radius = BorderRadius.circular(AppRadii.medium);
    final surface = isLight ? Colors.white : scheme.surfaceContainer;

    final text = base.textTheme.copyWith(
      displaySmall: base.textTheme.displaySmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        color: isLight ? navy : null,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: isLight ? navy : null,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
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
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.45),
    );

    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: isLight
          ? const Color(0xFFF5F8FC)
          : scheme.surface,
      extensions: [colors],
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: colors.border)),
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
      ),
      cardTheme: CardThemeData(
        elevation: AppElevation.card,
        margin: EdgeInsets.zero,
        color: surface,
        shadowColor: navy.withValues(alpha: isLight ? .07 : .18),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: colors.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.secondary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.error, width: 1.6),
        ),
        filled: true,
        fillColor: isLight ? Colors.white : scheme.surfaceContainerHigh,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      chipTheme: ChipThemeData(
        side: BorderSide(color: colors.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.small),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.medium),
            ),
          ),
          side: WidgetStatePropertyAll(BorderSide(color: colors.border)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: AppElevation.dialog,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.large),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: BorderSide(color: colors.border),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: scheme.primaryContainer,
        surfaceTintColor: Colors.transparent,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surface,
        indicatorColor: scheme.primaryContainer,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.secondary,
        linearTrackColor: scheme.secondaryContainer,
        circularTrackColor: scheme.secondaryContainer,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
