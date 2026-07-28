import 'package:flutter/material.dart';

class DibhPalette {
  const DibhPalette._();

  static const Color background = Color(0xFFF8F1E7);
  static const Color backgroundAlt = Color(0xFFFFFBF6);
  static const Color surface = Color(0xFFFFFCF8);
  static const Color surfaceSoft = Color(0xFFFFF5EA);
  static const Color surfaceStrong = Color(0xFFFFE7D0);
  static const Color border = Color(0xFFE9D1BC);
  static const Color primary = Color(0xFFF68A33);
  static const Color primaryDeep = Color(0xFF7C360C);
  static const Color primaryMuted = Color(0xFFFFC798);
  static const Color textPrimary = Color(0xFF23140C);
  static const Color textSecondary = Color(0xFF755945);
  static const Color success = Color(0xFF62A56D);
  static const Color warning = Color(0xFFD48420);
  static const Color danger = Color(0xFFC8542D);

  static const LinearGradient heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[Color(0xFFF9A254), Color(0xFFF47C2E)],
  );

  static const LinearGradient backgroundGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[Color(0xFFFFFBF6), Color(0xFFF9F0E2), Color(0xFFFFF8F2)],
  );
}
