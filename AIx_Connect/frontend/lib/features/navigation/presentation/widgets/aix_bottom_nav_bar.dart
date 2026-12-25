import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';

class AixNavDestination {
  const AixNavDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.badgeCount = 0,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final int badgeCount;
}

/// Floating pill bottom navigation bar with a smooth curved center cradle
/// for the primary action (e.g. Scan Card), styled with the OptiMatrix palette.
class AixBottomNavBar extends StatelessWidget {
  const AixBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.destinations,
    required this.onDestinationSelected,
    this.centerIndex,
  });

  final int currentIndex;
  final List<AixNavDestination> destinations;
  final ValueChanged<int> onDestinationSelected;

  /// Optional index of the destination rendered as the elevated center button.
  /// Defaults to the middle item when there is an odd count of >= 3 items.
  final int? centerIndex;

  static const double _barHeight = 70;
  static const double _horizontalMargin = 14;
  static const double _bottomMargin = 10;
  static const double _centerButtonSize = 56;
  static const double _centerRingSize = 66;
  static const double _centerOverflowTop = 22;

  @override
  Widget build(BuildContext context) {
    if (destinations.isEmpty) {
      return const SizedBox.shrink();
    }

    final resolvedCenterIndex = centerIndex ??
        (destinations.length >= 3 && destinations.length.isOdd
            ? destinations.length ~/ 2
            : null);

    final bottomSafeArea = MediaQuery.viewPaddingOf(context).bottom;
    final hasCenterFab =
        resolvedCenterIndex != null && resolvedCenterIndex < destinations.length;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        _horizontalMargin,
        0,
        _horizontalMargin,
        _bottomMargin + bottomSafeArea,
      ),
      child: SizedBox(
        height: _barHeight + (hasCenterFab ? _centerOverflowTop : 0),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            // Curved floating pill surface with soft shadow
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: _barHeight,
              child: CustomPaint(
                painter: _FloatingNotchedBarPainter(
                  hasNotch: hasCenterFab,
                  notchRadius: (_centerRingSize / 2) + 4,
                  notchDepth: hasCenterFab ? 16 : 0,
                  surfaceColor: AppColors.surfaceWhite,
                  shadowColor: AppColors.indigoPrimary,
                  borderColor: AppColors.borderLight.withValues(alpha: 0.7),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (int i = 0; i < destinations.length; i++)
                        if (i == resolvedCenterIndex)
                          Expanded(
                            child: _CenterLabelSlot(
                              label: destinations[i].label,
                              selected: i == currentIndex,
                              onTap: () {
                                if (i != currentIndex) {
                                  HapticFeedback.selectionClick();
                                }
                                onDestinationSelected(i);
                              },
                            ),
                          )
                        else
                          Expanded(
                            child: _NavBarItem(
                              destination: destinations[i],
                              selected: i == currentIndex,
                              onTap: () {
                                if (i != currentIndex) {
                                  HapticFeedback.selectionClick();
                                }
                                onDestinationSelected(i);
                              },
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ),
            // Elevated circular center action button with soft halo ring
            if (hasCenterFab)
              Positioned(
                top: 0,
                child: _CenterActionButton(
                  destination: destinations[resolvedCenterIndex],
                  selected: currentIndex == resolvedCenterIndex,
                  buttonSize: _centerButtonSize,
                  ringSize: _centerRingSize,
                  onTap: () {
                    if (resolvedCenterIndex != currentIndex) {
                      HapticFeedback.mediumImpact();
                    }
                    onDestinationSelected(resolvedCenterIndex);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FloatingNotchedBarPainter extends CustomPainter {
  const _FloatingNotchedBarPainter({
    required this.hasNotch,
    required this.notchRadius,
    required this.notchDepth,
    required this.surfaceColor,
    required this.shadowColor,
    required this.borderColor,
  });

  final bool hasNotch;
  final double notchRadius;
  final double notchDepth;
  final Color surfaceColor;
  final Color shadowColor;
  final Color borderColor;

  Path _buildPath(Size size) {
    final w = size.width;
    final h = size.height;
    final r = h / 2;

    if (!hasNotch) {
      return Path()
        ..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(0, 0, w, h),
            Radius.circular(r),
          ),
        );
    }

    final cx = w / 2;
    final shoulder = notchRadius + 24;
    final leftStart = cx - shoulder;
    final rightEnd = cx + shoulder;
    final valleyLeft = cx - notchRadius * 0.72;
    final valleyRight = cx + notchRadius * 0.72;

    return Path()
      ..moveTo(r, 0)
      ..lineTo(leftStart, 0)
      // Smooth wave dipping into the center cradle
      ..cubicTo(
        leftStart + 18,
        0,
        valleyLeft - 8,
        notchDepth,
        cx,
        notchDepth,
      )
      ..cubicTo(
        valleyRight + 8,
        notchDepth,
        rightEnd - 18,
        0,
        rightEnd,
        0,
      )
      ..lineTo(w - r, 0)
      ..arcToPoint(
        Offset(w - r, h),
        radius: Radius.circular(r),
      )
      ..lineTo(r, h)
      ..arcToPoint(
        Offset(r, 0),
        radius: Radius.circular(r),
      )
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _buildPath(size);

    // Ambient soft blue-tinted shadow
    canvas.drawPath(
      path.shift(const Offset(0, 8)),
      Paint()
        ..color = shadowColor.withValues(alpha: 0.11)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.drawPath(
      path.shift(const Offset(0, 2)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.04)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    // Main white pill surface
    canvas.drawPath(
      path,
      Paint()
        ..color = surfaceColor
        ..style = PaintingStyle.fill,
    );

    // Subtle crisp edge highlight
    canvas.drawPath(
      path,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
  }

  @override
  bool shouldRepaint(covariant _FloatingNotchedBarPainter oldDelegate) {
    return oldDelegate.hasNotch != hasNotch ||
        oldDelegate.notchRadius != notchRadius ||
        oldDelegate.notchDepth != notchDepth ||
        oldDelegate.surfaceColor != surfaceColor ||
        oldDelegate.shadowColor != shadowColor ||
        oldDelegate.borderColor != borderColor;
  }
}

class _CenterActionButton extends StatelessWidget {
  const _CenterActionButton({
    required this.destination,
    required this.selected,
    required this.buttonSize,
    required this.ringSize,
    required this.onTap,
  });

  final AixNavDestination destination;
  final bool selected;
  final double buttonSize;
  final double ringSize;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedScale(
          scale: selected ? 1.05 : 1.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutBack,
          child: Container(
            width: ringSize,
            height: ringSize,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.surfaceWhite.withValues(alpha: 0.96),
              boxShadow: [
                BoxShadow(
                  color: AppColors.indigoPrimary.withValues(alpha: 0.16),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: Colors.white.withValues(alpha: 0.9),
                  blurRadius: 6,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Container(
              width: buttonSize,
              height: buttonSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: selected
                    ? AppColors.heroGradient
                    : AppColors.primaryGradient,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.indigoPrimary
                        .withValues(alpha: selected ? 0.38 : 0.28),
                    blurRadius: selected ? 14 : 10,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CustomPaint(painter: _ScanReticleIconPainter()),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Minimalist rounded corner-bracket scan reticle with center scan line.
class _ScanReticleIconPainter extends CustomPainter {
  const _ScanReticleIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;
    const corner = 6.2;
    const r = 3.2;

    final path = Path()
      // Top-left bracket
      ..moveTo(0, corner)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(corner, 0)
      // Top-right bracket
      ..moveTo(w - corner, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, corner)
      // Bottom-right bracket
      ..moveTo(w, h - corner)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(w - corner, h)
      // Bottom-left bracket
      ..moveTo(corner, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, h - corner)
      // Center horizontal scan line
      ..moveTo(w * 0.22, h / 2)
      ..lineTo(w * 0.78, h / 2);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CenterLabelSlot extends StatelessWidget {
  const _CenterLabelSlot({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                letterSpacing: -0.1,
                color: selected
                    ? AppColors.indigoPrimary
                    : AppColors.textPrimary.withValues(alpha: 0.85),
              ),
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavBarItem extends StatelessWidget {
  const _NavBarItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final AixNavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final badgeText = destination.badgeCount > 99
        ? '99+'
        : destination.badgeCount.toString();

    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          splashColor: AppColors.indigoPrimary.withValues(alpha: 0.08),
          highlightColor: AppColors.indigoPrimary.withValues(alpha: 0.04),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 230),
              curve: Curves.easeOutCubic,
              height: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              decoration: BoxDecoration(
                color: selected
                    ? AppColors.indigoPrimary.withValues(alpha: 0.11)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedScale(
                    scale: selected ? 1.06 : 1.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          selected
                              ? destination.selectedIcon
                              : destination.icon,
                          size: 22,
                          color: selected
                              ? AppColors.indigoPrimary
                              : AppColors.textSecondary,
                        ),
                        if (destination.badgeCount > 0)
                          Positioned(
                            top: -5,
                            right: -8,
                            child: Container(
                              constraints: const BoxConstraints(
                                minWidth: 16,
                                minHeight: 16,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.magentaRose,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: AppColors.surfaceWhite,
                                  width: 1.5,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  badgeText,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    height: 1.1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        letterSpacing: -0.1,
                        color: selected
                            ? AppColors.indigoPrimary
                            : AppColors.textSecondary,
                      ),
                      child: Text(
                        destination.label,
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
