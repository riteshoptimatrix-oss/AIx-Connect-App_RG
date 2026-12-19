import 'package:material_ui/material_ui.dart';

/// OptiMatrix brand color system derived directly from the 5-petal logo & wordmark.
class AppColors {
  AppColors._();

  // Primary & Accent palette extracted from the OptiMatrix 5-petal mark
  static const Color indigoPrimary = Color(0xFF2F4598);
  static const Color indigoDeep = Color(0xFF1F2F70);
  static const Color ceruleanAccent = Color(0xFF1492C2);
  static const Color magentaRose = Color(0xFFD6247C);
  static const Color roseCoral = Color(0xFFE33B82);
  static const Color matrixCrimson = Color(0xFFC1272D);
  static const Color amberGold = Color(0xFFEFA92D);
  static const Color warmGold = Color(0xFFF5CE62);
  static const Color chartreuseLime = Color(0xFFC5CB38);
  static const Color pearlSilver = Color(0xFFD8D7D3);
  static const Color dustyMauve = Color(0xFFA799A2);

  // Neutral surfaces & typography
  static const Color scaffoldBackground = Color(0xFFF6F8FC);
  static const Color surfaceWhite = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFF0F3F9);
  static const Color surfaceMuted = Color(0xFFE9EDF6);
  static const Color borderLight = Color(0xFFE1E6F2);
  static const Color borderStrong = Color(0xFFCDD5E8);
  static const Color textPrimary = Color(0xFF101528);
  static const Color textSecondary = Color(0xFF525B75);
  static const Color textMuted = Color(0xFF848DA6);

  // Semantic feedback colors harmonized with the brand
  static const Color success = Color(0xFF1F8A5B);
  static const Color warning = Color(0xFFC98312);
  static const Color error = Color(0xFFC82855);
  static const Color info = Color(0xFF1492C2);

  // Dark mode surfaces
  static const Color darkBackground = Color(0xFF0C1020);
  static const Color darkSurface = Color(0xFF151B30);
  static const Color darkBorder = Color(0xFF252E4C);

  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [indigoPrimary, ceruleanAccent],
  );

  static const LinearGradient heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [indigoDeep, indigoPrimary, ceruleanAccent],
    stops: [0.0, 0.55, 1.0],
  );

  static const LinearGradient brandSpectrumGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [
      indigoPrimary,
      ceruleanAccent,
      chartreuseLime,
      amberGold,
      magentaRose,
    ],
  );

  static const LinearGradient vibrantAccentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [indigoPrimary, magentaRose, amberGold],
  );

  static List<BoxShadow> softShadow({Color? tint, double blur = 20, double y = 8}) {
    final base = tint ?? indigoPrimary;
    return [
      BoxShadow(
        color: base.withValues(alpha: 0.06),
        blurRadius: blur,
        offset: Offset(0, y),
      ),
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.02),
        blurRadius: 6,
        offset: const Offset(0, 2),
      ),
    ];
  }
}
