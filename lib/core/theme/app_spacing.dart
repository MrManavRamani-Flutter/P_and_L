import 'package:flutter/material.dart';

/// Spacing, border radius, and responsive breakpoint tokens.
class AppSpacing {
  AppSpacing._();

  // Spacing scale
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;

  // Border radii
  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;
  static const double radiusPill = 999;

  // Layout constraints
  static const double maxContentWidth = 1360;
  static const double minTapHeight = 46;

  // Responsive breakpoints (Windows, macOS, Android, iOS)
  static const double mobileMax = 600;
  static const double tabletMax = 1024;

  /// Standard page padding that adapts cleanly to screen width.
  static EdgeInsets pagePadding(double width) {
    if (width < mobileMax) {
      return const EdgeInsets.all(md);
    }
    if (width < tabletMax) {
      return const EdgeInsets.all(lg);
    }
    return const EdgeInsets.all(xxl);
  }
}

