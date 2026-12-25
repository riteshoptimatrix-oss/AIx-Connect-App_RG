import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../data/models/dashboard_models.dart';

class WelcomeSummarySection extends StatelessWidget {
  const WelcomeSummarySection({
    super.key,
    required this.user,
    required this.summary,
    required this.summaryAvailable,
    required this.isLoading,
  });

  final UserModel? user;
  final DashboardSummary? summary;
  final bool summaryAvailable;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final displayName =
        (user?.fullName.trim().isNotEmpty ?? false) ? user!.fullName : 'User';
    final avatarUrl = AppConfig.resolveUrl(user?.avatarUrl ?? '');

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: AppColors.indigoPrimary.withValues(alpha: 0.20),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: -36,
            right: -28,
            child: IgnorePointer(
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.08),
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const BrandSpectrumBar(height: 3),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.22),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.55),
                              width: 1.5,
                            ),
                          ),
                      child: ClipOval(
                        child: avatarUrl.isNotEmpty
                            ? Image.network(
                                avatarUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Center(
                                  child: Text(
                                    displayName[0].toUpperCase(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              )
                            : Center(
                                child: Text(
                                  displayName[0].toUpperCase(),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Welcome back, $displayName',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            user?.email ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isNarrow = constraints.maxWidth < 360;
                    final items = [
                      _StatTile(
                        label: 'Total Contacts',
                        value: isLoading
                            ? '...'
                            : (summaryAvailable && summary != null
                                ? '${summary!.totalContacts}'
                                : '—'),
                        icon: Icons.people_outline_rounded,
                        accentColor: AppColors.warmGold,
                      ),
                      _StatTile(
                        label: 'New Leads',
                        value: isLoading
                            ? '...'
                            : (summaryAvailable && summary != null
                                ? '${summary!.newLeads}'
                                : '—'),
                        icon: Icons.auto_awesome_outlined,
                        accentColor: AppColors.chartreuseLime,
                      ),
                      _StatTile(
                        label: "Today's Meetings",
                        value: isLoading
                            ? '...'
                            : (summaryAvailable && summary != null
                                ? '${summary!.todaysMeetings}'
                                : '—'),
                        icon: Icons.event_available_outlined,
                        accentColor: AppColors.roseCoral,
                      ),
                    ];

                    if (isNarrow) {
                      return Column(
                        children: items
                            .map(
                              (tile) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: tile,
                              ),
                            )
                            .toList(),
                      );
                    }

                    return Row(
                      children: [
                        Expanded(child: items[0]),
                        const SizedBox(width: 10),
                        Expanded(child: items[1]),
                        const SizedBox(width: 10),
                        Expanded(child: items[2]),
                      ],
                    );
                  },
                ),
                if (!isLoading && !summaryAvailable) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Dashboard statistics will appear once the analytics API is connected.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.82),
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.accentColor,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.25),
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accentColor.withValues(alpha: 0.26),
            ),
            child: Icon(icon, color: Colors.white, size: 17),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.88),
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
