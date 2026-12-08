/// NovaDrop brand palette and semantic color roles from docs/brand/BRAND.md.
library;

import 'package:flutter/material.dart';

/// Canonical hex palette shared between branding assets and Flutter UI.
abstract final class BrandColors {
  // Primary brand blue (Cobalt)
  static const Color primary = Color(0xFF1D5FD6);
  static const Color primaryDark = Color(0xFF133E94);
  static const Color primaryLight = Color(0xFF5A95F8);

  // Brand spark accent (Amber)
  static const Color accent = Color(0xFFF59E0B);

  // Light theme surfaces & ink
  static const Color surfaceLight = Color(0xFFFAFAFB);
  static const Color surfaceLowLight = Color(0xFFF3F4F6);
  static const Color surfaceHighLight = Color(0xFFFFFFFF);
  static const Color outlineLight = Color(0x2414171F);
  static const Color textPrimaryLight = Color(0xFF14171F);
  static const Color textSecondaryLight = Color(0xFF4B5262);
  static const Color textMutedLight = Color(0xFF6B7280);
  static const Color rowHoverLight = Color(0xFFEEF2F7);
  static const Color rowSelectedLight = Color(0xFFE3ECFD);
  static const Color secondaryContainerLight = Color(0xFFE1EBFC);
  static const Color onSecondaryContainerLight = Color(0xFF133E94);
  static const Color trackLight = Color(0xFFE5E7EB);

  // Dark theme surfaces & ink
  static const Color surfaceDark = Color(0xFF14161A);
  static const Color surfaceLowDark = Color(0xFF1B1E24);
  static const Color surfaceHighDark = Color(0xFF22262E);
  static const Color outlineDark = Color(0x26EEF1F6);
  static const Color textPrimaryDark = Color(0xFFEEF1F6);
  static const Color textSecondaryDark = Color(0xFFB4BCC9);
  static const Color textMutedDark = Color(0xFF8892A4);
  static const Color rowHoverDark = Color(0xFF20242C);
  static const Color rowSelectedDark = Color(0xFF1E2D4A);
  static const Color secondaryContainerDark = Color(0xFF1E3258);
  static const Color onSecondaryContainerDark = Color(0xFFBFD7FF);
  static const Color trackDark = Color(0xFF2B303B);

  // Semantic transfer statuses
  static const Color statusDoneLight = Color(0xFF16803C);
  static const Color statusDoneDark = Color(0xFF4ADE80);
  static const Color statusWarningLight = Color(0xFFD97706);
  static const Color statusWarningDark = Color(0xFFFBBF24);
  static const Color statusErrorLight = Color(0xFFDC2626);
  static const Color statusErrorDark = Color(0xFFF87171);

  // Window close button hover red
  static const Color windowCloseRed = Color(0xFFDC2626);

  // Category icon tile colors (background tint + icon foreground)
  static ({Color bg, Color fg}) categoryTile(
    String category,
    Brightness brightness,
  ) {
    final isDark = brightness == Brightness.dark;
    switch (category) {
      case 'Compressed':
        return isDark
            ? (bg: const Color(0xFF2D2518), fg: const Color(0xFFFBBF24))
            : (bg: const Color(0xFFFEF3C7), fg: const Color(0xFFB45309));
      case 'Documents':
        return isDark
            ? (bg: const Color(0xFF1A2840), fg: const Color(0xFF60A5FA))
            : (bg: const Color(0xFFDBEAFE), fg: const Color(0xFF1D4ED8));
      case 'Music':
        return isDark
            ? (bg: const Color(0xFF2E1E38), fg: const Color(0xFFC084FC))
            : (bg: const Color(0xFFF3E8FF), fg: const Color(0xFF7E22CE));
      case 'Programs':
        return isDark
            ? (bg: const Color(0xFF172E26), fg: const Color(0xFF34D399))
            : (bg: const Color(0xFFD1FAE5), fg: const Color(0xFF047857));
      case 'Video':
        return isDark
            ? (bg: const Color(0xFF331D24), fg: const Color(0xFFFB7185))
            : (bg: const Color(0xFFFFE4E6), fg: const Color(0xFFBE123C));
      default:
        return isDark
            ? (bg: const Color(0xFF242933), fg: const Color(0xFF9CA3AF))
            : (bg: const Color(0xFFF1F5F9), fg: const Color(0xFF475569));
    }
  }
}
