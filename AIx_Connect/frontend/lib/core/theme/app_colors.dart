import 'package:material_ui/material_ui.dart';

/// Brand color system derived directly from logo_mark.png.
class AppColors {
  AppColors._();

  // Primary & Accent palette extracted from the 5-petal brand mark
  static const Color indigoPrimary = Color(0xFF404E99);
  static const Color ceruleanAccent = Color(0xFF248FBE);
  static const Color magentaRose = Color(0xFFD0378C);
  static const Color roseCoral = Color(0xFFDE3B76);
  static const Color amberGold = Color(0xFFEDB943);
  static const Color warmGold = Color(0xFFE5C979);
  static const Color chartreuseLime = Color(0xFFDED765);
  static const Color pearlSilver = Color(0xFFDED9CC);
  static const Color dustyMauve = Color(0xFFB59DA5);

  // Neutral surfaces & typography
  static const Color scaffoldBackground = Color(0xFFF7F8FC);
  static const Color surfaceWhite = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFF1F3F9);
  static const Color borderLight = Color(0xFFE2E6F2);
  static const Color textPrimary = Color(0xFF151A2D);
  static const Color textSecondary = Color(0xFF5A627A);
  static const Color textMuted = Color(0xFF8B93AA);

  // Semantic feedback colors harmonized with the brand
  static const Color success = Color(0xFF2E8B57);
  static const Color warning = Color(0xFFD49217);
  static const Color error = Color(0xFFD32F5C);

  // Dark mode surfaces
  static const Color darkBackground = Color(0xFF0E1222);
  static const Color darkSurface = Color(0xFF161C32);
  static const Color darkBorder = Color(0xFF262E4D);

  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [indigoPrimary, ceruleanAccent],
  );

  static const LinearGradient vibrantAccentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [indigoPrimary, magentaRose, amberGold],
  );
}
