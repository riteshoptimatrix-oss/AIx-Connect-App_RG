import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';

/// Signature 5-petal OptiMatrix spectrum ribbon used beneath headers & hero cards.
class BrandSpectrumBar extends StatelessWidget {
  const BrandSpectrumBar({
    super.key,
    this.height = 3,
    this.borderRadius,
  });

  final double height;
  final BorderRadiusGeometry? borderRadius;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: AppColors.brandSpectrumGradient,
        borderRadius: borderRadius,
      ),
    );
  }
}

/// Subtle brand-inspired translucent petal washes echoing the OptiMatrix logo.
class BrandBackground extends StatelessWidget {
  const BrandBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: AppColors.scaffoldBackground),
        Positioned(
          top: -110,
          right: -80,
          child: _GlowOrb(
            size: 320,
            color: AppColors.ceruleanAccent.withValues(alpha: 0.11),
          ),
        ),
        Positioned(
          top: 40,
          left: -120,
          child: _GlowOrb(
            size: 280,
            color: AppColors.indigoPrimary.withValues(alpha: 0.08),
          ),
        ),
        Positioned(
          top: 280,
          right: -110,
          child: _GlowOrb(
            size: 240,
            color: AppColors.chartreuseLime.withValues(alpha: 0.09),
          ),
        ),
        Positioned(
          bottom: -110,
          right: -70,
          child: _GlowOrb(
            size: 320,
            color: AppColors.magentaRose.withValues(alpha: 0.075),
          ),
        ),
        Positioned(
          bottom: 20,
          left: -90,
          child: _GlowOrb(
            size: 240,
            color: AppColors.amberGold.withValues(alpha: 0.095),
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
