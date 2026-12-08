/// Strict design system tokens for NovaDrop desktop UI.
/// Every spacing, radius, dimension, typography, and motion value in `app/`
/// derives from this file.
library;

import 'package:flutter/material.dart';

/// Spacing scale: strictly 4, 8, 12, 16, 24, 32.
abstract final class NovaSpace {
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;
}

/// Border radii: strictly 6 (small), 10 (cards & inputs), 14 (dialogs).
abstract final class NovaRadius {
  static const double small = 6;
  static const double card = 10;
  static const double dialog = 14;

  static final BorderRadius smallBorder = BorderRadius.circular(small);
  static final BorderRadius cardBorder = BorderRadius.circular(card);
  static final BorderRadius dialogBorder = BorderRadius.circular(dialog);
}

/// Fixed desktop layout dimensions.
abstract final class NovaDimens {
  static const double titleBarHeight = 36;
  static const double toolbarButtonHeight = 56;
  static const double toolbarHeight = 64; // 56 button + 4 top + 4 bottom
  static const double sidebarExpandedWidth = 240;
  static const double sidebarCollapsedWidth = 56;
  static const double sidebarItemHeight = 40;
  static const double tableHeaderHeight = 36;
  static const double tableRowHeight = 44;
  static const double statusBarHeight = 28;
  static const double dialogWidth = 560;
  static const double iconToolbar = 20;
  static const double iconTable = 18;
  static const double categoryTileSize = 32;
}

/// Typography scale: Inter with NotoSansBengali fallback.
/// Sizes: 12 caption, 13 table body, 14 body, 16 dialog title, 20 page title.
/// Weights: 400 / 500 / 600 only.
abstract final class NovaType {
  static const String fontFamily = 'Inter';
  static const List<String> fontFallback = <String>['NotoSansBengali'];

  static const double caption = 12;
  static const double tableBody = 13;
  static const double body = 14;
  static const double dialogTitle = 16;
  static const double pageTitle = 20;

  static const FontWeight regular = FontWeight.w400;
  static const FontWeight medium = FontWeight.w500;
  static const FontWeight semiBold = FontWeight.w600;

  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static TextStyle style({
    required double size,
    FontWeight weight = regular,
    Color? color,
    bool tabularFigures = false,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
      fontFeatures: tabularFigures ? tabular : null,
    );
  }
}

/// Motion timings: crisp ease-out, zero bouncy springs.
abstract final class NovaMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration standard = Duration(milliseconds: 180);
  static const Duration progress = Duration(milliseconds: 200);
  static const Curve curve = Curves.easeOut;
}
