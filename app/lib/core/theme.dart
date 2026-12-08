/// Material 3 desktop theme for NovaDrop built exclusively from
/// [BrandColors] and [NovaSpace]/[NovaRadius]/[NovaType]/[NovaMotion].
library;

import 'package:flutter/material.dart';

import 'theme/brand_colors.dart';
import 'theme/tokens.dart';

export 'theme/brand_colors.dart';
export 'theme/tokens.dart';

/// Primary seed accent color for NovaDrop's Material 3 palette (matches BRAND.md).
const Color kNovaSeedColor = BrandColors.primary;

/// Brand accent color used for the Nova spark in BRAND.md.
const Color kNovaAccentColor = BrandColors.accent;

/// Returns the horizontal NovaDrop logo asset path matching [brightness].
String novaHorizontalLogoAsset(Brightness brightness) =>
    brightness == Brightness.dark
        ? 'assets/brand/logo-horizontal-dark.png'
        : 'assets/brand/logo-horizontal-light.png';

/// Square NovaDrop brand mark asset path.
const String kNovaLogoMarkAsset = 'assets/brand/logo-mark-512.png';

/// Semantic desktop surface and transfer-state colors.
class NovaColors extends ThemeExtension<NovaColors> {
  const NovaColors({
    required this.canvas,
    required this.chromeSurface,
    required this.dialogSurface,
    required this.rowHover,
    required this.rowSelected,
    required this.hairline,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.statusActive,
    required this.statusDone,
    required this.statusWarning,
    required this.statusError,
    required this.segmentTrack,
  });

  final Color canvas;
  final Color chromeSurface;
  final Color dialogSurface;
  final Color rowHover;
  final Color rowSelected;
  final Color hairline;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color statusActive;
  final Color statusDone;
  final Color statusWarning;
  final Color statusError;
  final Color segmentTrack;

  static const NovaColors light = NovaColors(
    canvas: BrandColors.surfaceLight,
    chromeSurface: BrandColors.surfaceLowLight,
    dialogSurface: BrandColors.surfaceHighLight,
    rowHover: BrandColors.rowHoverLight,
    rowSelected: BrandColors.rowSelectedLight,
    hairline: BrandColors.outlineLight,
    textPrimary: BrandColors.textPrimaryLight,
    textSecondary: BrandColors.textSecondaryLight,
    textMuted: BrandColors.textMutedLight,
    statusActive: BrandColors.primary,
    statusDone: BrandColors.statusDoneLight,
    statusWarning: BrandColors.statusWarningLight,
    statusError: BrandColors.statusErrorLight,
    segmentTrack: BrandColors.trackLight,
  );

  static const NovaColors dark = NovaColors(
    canvas: BrandColors.surfaceDark,
    chromeSurface: BrandColors.surfaceLowDark,
    dialogSurface: BrandColors.surfaceHighDark,
    rowHover: BrandColors.rowHoverDark,
    rowSelected: BrandColors.rowSelectedDark,
    hairline: BrandColors.outlineDark,
    textPrimary: BrandColors.textPrimaryDark,
    textSecondary: BrandColors.textSecondaryDark,
    textMuted: BrandColors.textMutedDark,
    statusActive: BrandColors.primaryLight,
    statusDone: BrandColors.statusDoneDark,
    statusWarning: BrandColors.statusWarningDark,
    statusError: BrandColors.statusErrorDark,
    segmentTrack: BrandColors.trackDark,
  );

  @override
  NovaColors copyWith({
    Color? canvas,
    Color? chromeSurface,
    Color? dialogSurface,
    Color? rowHover,
    Color? rowSelected,
    Color? hairline,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? statusActive,
    Color? statusDone,
    Color? statusWarning,
    Color? statusError,
    Color? segmentTrack,
  }) {
    return NovaColors(
      canvas: canvas ?? this.canvas,
      chromeSurface: chromeSurface ?? this.chromeSurface,
      dialogSurface: dialogSurface ?? this.dialogSurface,
      rowHover: rowHover ?? this.rowHover,
      rowSelected: rowSelected ?? this.rowSelected,
      hairline: hairline ?? this.hairline,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      statusActive: statusActive ?? this.statusActive,
      statusDone: statusDone ?? this.statusDone,
      statusWarning: statusWarning ?? this.statusWarning,
      statusError: statusError ?? this.statusError,
      segmentTrack: segmentTrack ?? this.segmentTrack,
    );
  }

  @override
  NovaColors lerp(ThemeExtension<NovaColors>? other, double t) {
    if (other is! NovaColors) return this;
    return NovaColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      chromeSurface: Color.lerp(chromeSurface, other.chromeSurface, t)!,
      dialogSurface: Color.lerp(dialogSurface, other.dialogSurface, t)!,
      rowHover: Color.lerp(rowHover, other.rowHover, t)!,
      rowSelected: Color.lerp(rowSelected, other.rowSelected, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      statusActive: Color.lerp(statusActive, other.statusActive, t)!,
      statusDone: Color.lerp(statusDone, other.statusDone, t)!,
      statusWarning: Color.lerp(statusWarning, other.statusWarning, t)!,
      statusError: Color.lerp(statusError, other.statusError, t)!,
      segmentTrack: Color.lerp(segmentTrack, other.segmentTrack, t)!,
    );
  }
}

/// Builds NovaDrop's light or dark Material 3 desktop [ThemeData].
ThemeData buildNovaTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final nova = isDark ? NovaColors.dark : NovaColors.light;

  final baseScheme = ColorScheme.fromSeed(
    seedColor: BrandColors.primary,
    brightness: brightness,
  );

  final scheme = baseScheme.copyWith(
    primary: isDark ? BrandColors.primaryLight : BrandColors.primary,
    onPrimary: isDark ? const Color(0xFF0B1C3A) : Colors.white,
    primaryContainer: isDark
        ? const Color(0xFF1B335E)
        : const Color(0xFFDCE8FD),
    onPrimaryContainer: isDark
        ? const Color(0xFFD6E4FF)
        : BrandColors.primaryDark,
    secondary: isDark ? BrandColors.primaryLight : BrandColors.primaryDark,
    secondaryContainer: isDark
        ? BrandColors.secondaryContainerDark
        : BrandColors.secondaryContainerLight,
    onSecondaryContainer: isDark
        ? BrandColors.onSecondaryContainerDark
        : BrandColors.onSecondaryContainerLight,
    tertiary: BrandColors.accent,
    error: nova.statusError,
    surface: nova.canvas,
    onSurface: nova.textPrimary,
    onSurfaceVariant: nova.textSecondary,
    surfaceContainerLowest: nova.canvas,
    surfaceContainerLow: nova.chromeSurface,
    surfaceContainer: nova.chromeSurface,
    surfaceContainerHigh: nova.dialogSurface,
    surfaceContainerHighest: isDark
        ? const Color(0xFF282D37)
        : const Color(0xFFE9ECF2),
    outline: nova.textMuted.withValues(alpha: 0.45),
    outlineVariant: nova.hairline,
    shadow: Colors.transparent,
    surfaceTint: Colors.transparent,
  );

  final textTheme = TextTheme(
    headlineSmall: NovaType.style(
      size: NovaType.pageTitle,
      weight: NovaType.semiBold,
      color: nova.textPrimary,
    ),
    titleLarge: NovaType.style(
      size: NovaType.pageTitle,
      weight: NovaType.semiBold,
      color: nova.textPrimary,
    ),
    titleMedium: NovaType.style(
      size: NovaType.dialogTitle,
      weight: NovaType.semiBold,
      color: nova.textPrimary,
    ),
    titleSmall: NovaType.style(
      size: NovaType.body,
      weight: NovaType.semiBold,
      color: nova.textPrimary,
    ),
    bodyLarge: NovaType.style(
      size: NovaType.body,
      weight: NovaType.regular,
      color: nova.textPrimary,
    ),
    bodyMedium: NovaType.style(
      size: NovaType.tableBody,
      weight: NovaType.regular,
      color: nova.textPrimary,
    ),
    bodySmall: NovaType.style(
      size: NovaType.caption,
      weight: NovaType.regular,
      color: nova.textSecondary,
    ),
    labelLarge: NovaType.style(
      size: NovaType.tableBody,
      weight: NovaType.medium,
      color: nova.textPrimary,
    ),
    labelMedium: NovaType.style(
      size: NovaType.caption,
      weight: NovaType.medium,
      color: nova.textPrimary,
    ),
    labelSmall: NovaType.style(
      size: NovaType.caption,
      weight: NovaType.medium,
      color: nova.textMuted,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: NovaType.fontFamily,
    fontFamilyFallback: NovaType.fontFallback,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    dividerColor: scheme.outlineVariant,
    textTheme: textTheme,
    extensions: <ThemeExtension<dynamic>>[nova],
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      isDense: true,
      floatingLabelBehavior: FloatingLabelBehavior.auto,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: NovaSpace.s12,
        vertical: NovaSpace.s12,
      ),
      labelStyle: NovaType.style(
        size: NovaType.tableBody,
        weight: NovaType.regular,
        color: nova.textSecondary,
      ),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
        final Color labelColor;
        if (states.contains(WidgetState.error)) {
          labelColor = nova.statusError;
        } else if (states.contains(WidgetState.focused)) {
          labelColor = scheme.primary;
        } else {
          labelColor = nova.textSecondary;
        }
        return NovaType.style(
          size: NovaType.caption,
          weight: NovaType.medium,
          color: labelColor,
        );
      }),
      hintStyle: NovaType.style(
        size: NovaType.tableBody,
        weight: NovaType.regular,
        color: nova.textMuted,
      ),
      border: OutlineInputBorder(
        borderRadius: NovaRadius.cardBorder,
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: NovaRadius.cardBorder,
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: NovaRadius.cardBorder,
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: NovaRadius.cardBorder,
        borderSide: BorderSide(color: nova.statusError),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: NovaRadius.cardBorder,
        borderSide: BorderSide(color: nova.statusError, width: 1.5),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: NovaRadius.cardBorder,
        borderSide: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        elevation: 0,
        shadowColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(
          horizontal: NovaSpace.s16,
          vertical: NovaSpace.s8,
        ),
        minimumSize: const Size(0, 40),
        shape: RoundedRectangleBorder(borderRadius: NovaRadius.smallBorder),
        textStyle: NovaType.style(
          size: NovaType.tableBody,
          weight: NovaType.medium,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        elevation: 0,
        shadowColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(
          horizontal: NovaSpace.s16,
          vertical: NovaSpace.s8,
        ),
        minimumSize: const Size(0, 40),
        side: BorderSide(
          color: nova.textMuted.withValues(alpha: isDark ? 0.36 : 0.38),
        ),
        shape: RoundedRectangleBorder(borderRadius: NovaRadius.smallBorder),
        textStyle: NovaType.style(
          size: NovaType.tableBody,
          weight: NovaType.medium,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        elevation: 0,
        shadowColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(
          horizontal: NovaSpace.s12,
          vertical: NovaSpace.s8,
        ),
        minimumSize: const Size(0, 40),
        shape: RoundedRectangleBorder(borderRadius: NovaRadius.smallBorder),
        textStyle: NovaType.style(
          size: NovaType.tableBody,
          weight: NovaType.medium,
        ),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      side: BorderSide(color: nova.textMuted.withValues(alpha: 0.6), width: 1.5),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    switchTheme: SwitchThemeData(
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: NovaRadius.dialogBorder,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: NovaRadius.cardBorder,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      textStyle: NovaType.style(
        size: NovaType.tableBody,
        color: nova.textPrimary,
      ),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll<Color>(
          scheme.surfaceContainerHigh,
        ),
        surfaceTintColor: const WidgetStatePropertyAll<Color>(
          Colors.transparent,
        ),
        elevation: const WidgetStatePropertyAll<double>(2),
        side: WidgetStatePropertyAll<BorderSide>(
          BorderSide(color: scheme.outlineVariant),
        ),
        shape: WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(borderRadius: NovaRadius.cardBorder),
        ),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 1,
      space: 1,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.resolveWith<double>(
        (states) => states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.dragged)
            ? 8
            : 6,
      ),
      radius: const Radius.circular(NovaRadius.small),
      thumbColor: WidgetStateProperty.resolveWith<Color>((states) {
        final alpha = states.contains(WidgetState.dragged)
            ? 0.55
            : (states.contains(WidgetState.hovered) ? 0.40 : 0.25);
        return nova.textMuted.withValues(alpha: alpha);
      }),
      trackVisibility: const WidgetStatePropertyAll<bool>(false),
      crossAxisMargin: 2,
      mainAxisMargin: 2,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 450),
      padding: const EdgeInsets.symmetric(
        horizontal: NovaSpace.s8,
        vertical: NovaSpace.s4,
      ),
      decoration: BoxDecoration(
        color: isDark ? BrandColors.textPrimaryDark : BrandColors.textPrimaryLight,
        borderRadius: NovaRadius.smallBorder,
      ),
      textStyle: NovaType.style(
        size: NovaType.caption,
        weight: NovaType.medium,
        color: isDark ? BrandColors.textPrimaryLight : BrandColors.textPrimaryDark,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: isDark
          ? BrandColors.surfaceHighDark
          : BrandColors.textPrimaryLight,
      contentTextStyle: NovaType.style(
        size: NovaType.tableBody,
        color: BrandColors.textPrimaryDark,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: NovaRadius.cardBorder,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
  );
}

/// Convenience helper to access [NovaColors] from any [BuildContext].
extension NovaThemeContext on BuildContext {
  NovaColors get novaColors =>
      Theme.of(this).extension<NovaColors>() ?? NovaColors.light;
}
