import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const primary = Color(0xFFFFB600);
  static const onPrimary = Color(0xFF111827);
  static const primaryContainer = Color(0xFFFEF3C7);
  static const softGoldSurface = Color(0xFFFFFBEB);
  static const darkGoldText = Color(0xFF78350F);
  static const appSurface = Color(0xFFF8F9FA);
  static const card = Color(0xFFFFFFFF);
  static const border = Color(0xFFE5E7EB);
  static const mutedText = Color(0xFF6B7280);
  static const businessBadgeBackground = Color(0xFFDBEAFE);
  static const businessBadgeText = Color(0xFF1E40AF);
}

abstract final class AppTheme {
  static TextStyle currencyTextStyle(TextStyle? base) {
    return (base ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static final ThemeData light = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: const ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.primary,
      onPrimary: AppColors.onPrimary,
      primaryContainer: AppColors.primaryContainer,
      onPrimaryContainer: AppColors.darkGoldText,
      secondary: AppColors.darkGoldText,
      onSecondary: Colors.white,
      secondaryContainer: AppColors.softGoldSurface,
      onSecondaryContainer: AppColors.darkGoldText,
      tertiary: AppColors.businessBadgeText,
      onTertiary: Colors.white,
      tertiaryContainer: AppColors.businessBadgeBackground,
      onTertiaryContainer: AppColors.businessBadgeText,
      error: Color(0xFFB91C1C),
      onError: Colors.white,
      errorContainer: Color(0xFFFEE2E2),
      onErrorContainer: Color(0xFF7F1D1D),
      surface: AppColors.appSurface,
      onSurface: AppColors.onPrimary,
      onSurfaceVariant: AppColors.mutedText,
      outline: AppColors.border,
      outlineVariant: AppColors.border,
      shadow: Colors.black12,
      scrim: Colors.black54,
      inverseSurface: AppColors.onPrimary,
      onInverseSurface: Colors.white,
      inversePrimary: AppColors.primaryContainer,
      surfaceTint: AppColors.primary,
    ),
    scaffoldBackgroundColor: AppColors.appSurface,
    cardTheme: const CardThemeData(
      color: AppColors.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        side: BorderSide(color: AppColors.border),
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.appSurface,
      foregroundColor: AppColors.onPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
    ),
    dividerColor: AppColors.border,
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.primary,
      linearTrackColor: AppColors.primaryContainer,
    ),
    textTheme: ThemeData.light().textTheme.apply(
          bodyColor: AppColors.onPrimary,
          displayColor: AppColors.onPrimary,
        ),
  );
}
