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

/// Elevated curved mobile bottom navigation bar styled with the OptiMatrix palette.
class AixBottomNavBar extends StatelessWidget {
  const AixBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.destinations,
    required this.onDestinationSelected,
  });

  final int currentIndex;
  final List<AixNavDestination> destinations;
  final ValueChanged<int> onDestinationSelected;

  static const double _barHeight = 66;
  static const double _horizontalInset = 6;
  static const double _topCornerRadius = 24;

  @override
  Widget build(BuildContext context) {
    if (destinations.isEmpty) {
      return const SizedBox.shrink();
    }
    final safeIndex = currentIndex.clamp(0, destinations.length - 1);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(_topCornerRadius),
        ),
        border: Border(
          top: BorderSide(
            color: AppColors.borderLight.withValues(alpha: 0.95),
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.indigoPrimary.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, -6),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, -1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(_topCornerRadius),
        ),
        child: Material(
          color: Colors.transparent,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _horizontalInset),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final count = destinations.length;
                  final slotWidth =
                      count > 0 ? constraints.maxWidth / count : 0.0;
                  final indicatorWidth =
                      (slotWidth * 0.42).clamp(18.0, 30.0);
                  final indicatorLeft = count > 0
                      ? (slotWidth * safeIndex) +
                          ((slotWidth - indicatorWidth) / 2)
                      : 0.0;

                  return SizedBox(
                    height: _barHeight,
                    child: Stack(
                      children: [
                        if (count > 0)
                          AnimatedPositioned(
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            top: 0,
                            left: indicatorLeft,
                            width: indicatorWidth,
                            height: 3,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: AppColors.primaryGradient,
                                borderRadius: const BorderRadius.vertical(
                                  bottom: Radius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (int i = 0; i < count; i++)
                              Expanded(
                                child: _NavBarItem(
                                  destination: destinations[i],
                                  selected: i == safeIndex,
                                  onTap: () {
                                    if (i != safeIndex) {
                                      HapticFeedback.selectionClick();
                                    }
                                    onDestinationSelected(i);
                                  },
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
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
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        splashColor: AppColors.indigoPrimary.withValues(alpha: 0.08),
        highlightColor: AppColors.indigoPrimary.withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 7, 2, 5),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: EdgeInsets.symmetric(
                  horizontal: selected ? 11 : 8,
                  vertical: 4.5,
                ),
                decoration: BoxDecoration(
                  gradient: selected
                      ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            AppColors.indigoPrimary.withValues(alpha: 0.14),
                            AppColors.ceruleanAccent.withValues(alpha: 0.10),
                          ],
                        )
                      : null,
                  borderRadius: BorderRadius.circular(13),
                  border: selected
                      ? Border.all(
                          color: AppColors.indigoPrimary.withValues(alpha: 0.18),
                        )
                      : Border.all(color: Colors.transparent),
                ),
                child: AnimatedScale(
                  scale: selected ? 1.08 : 1.0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutBack,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        selected
                            ? destination.selectedIcon
                            : destination.icon,
                        size: 21,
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
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: 15,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 200),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      letterSpacing: -0.1,
                      color: selected
                          ? AppColors.indigoPrimary
                          : AppColors.textMuted,
                    ),
                    child: Text(
                      destination.label,
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
