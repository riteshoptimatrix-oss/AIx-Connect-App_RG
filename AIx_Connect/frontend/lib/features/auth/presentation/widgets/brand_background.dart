import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';

/// Subtle brand-inspired translucent petal washes echoing logo_mark.png.
class BrandBackground extends StatelessWidget {
  const BrandBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(color: AppColors.scaffoldBackground),
        Positioned(
          top: -90,
          right: -70,
          child: _GlowOrb(
            size: 260,
            color: AppColors.ceruleanAccent.withValues(alpha: 0.10),
          ),
        ),
        Positioned(
          top: 60,
          left: -100,
          child: _GlowOrb(
            size: 240,
            color: AppColors.indigoPrimary.withValues(alpha: 0.08),
          ),
        ),
        Positioned(
          bottom: -100,
          right: -60,
          child: _GlowOrb(
            size: 280,
            color: AppColors.magentaRose.withValues(alpha: 0.07),
          ),
        ),
        Positioned(
          bottom: 40,
          left: -80,
          child: _GlowOrb(
            size: 200,
            color: AppColors.amberGold.withValues(alpha: 0.09),
          ),
        ),
        child,
      ],
    );
  }
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}
