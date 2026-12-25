import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../easyadserver/presentation/widgets/easyadserver_sync_helper.dart';
import '../../../leadfinder/presentation/widgets/leadfinder_sync_helper.dart';
import '../providers/dashboard_provider.dart';
import '../widgets/ask_network_search_section.dart';
import '../widgets/dashboard_feeds_sections.dart';
import '../widgets/quick_actions_section.dart';
import '../widgets/welcome_summary_section.dart';

class HomeDashboardPage extends StatefulWidget {
  const HomeDashboardPage({
    super.key,
    required this.onNavigateToTab,
    required this.onOpenMapWithFilter,
  });

  final void Function(int tabIndex) onNavigateToTab;
  final void Function(String? areaFilter) onOpenMapWithFilter;

  @override
  State<HomeDashboardPage> createState() => _HomeDashboardPageState();
}

class _HomeDashboardPageState extends State<HomeDashboardPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<DashboardProvider>().loadDashboard();
        readLeadFinderProviderSafely(context)?.loadStatus();
        readEasyAdServerProviderSafely(context)?.loadStatus();
      }
    });
  }

  Future<void> _handleSessionExpired() async {
    final auth = context.read<AuthProvider>();
    await auth.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final dashboard = context.watch<DashboardProvider>();

    if (dashboard.sessionExpired) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _handleSessionExpired();
        }
      });
    }

    return LayoutBuilder(
      builder: (context, viewportConstraints) {
        final horizontalPadding =
            viewportConstraints.maxWidth >= 600 ? 24.0 : 14.0;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            10,
            horizontalPadding,
            20,
          ),
          child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                if (dashboard.errorMessage != null) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.error.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          color: AppColors.error,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            dashboard.errorMessage!,
                            style: const TextStyle(
                              color: AppColors.error,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                WelcomeSummarySection(
                  user: auth.user,
                  summary: dashboard.summary,
                  summaryAvailable: dashboard.summaryAvailable,
                  isLoading: dashboard.isLoading,
                ),
                const SizedBox(height: 16),
                const AskNetworkSearchSection(),
                const SizedBox(height: 16),
                QuickActionsSection(
                  onScanCardTap: () => widget.onNavigateToTab(2),
                  onOpenMapTab: () => widget.onNavigateToTab(1),
                  onOpenContactsTab: () => widget.onNavigateToTab(3),
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    if (width < 680) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LeadFinderSection(
                            onOpenMap: () => widget.onNavigateToTab(1),
                            onOpenContacts: () => widget.onNavigateToTab(3),
                          ),
                          const SizedBox(height: 16),
                          const UpcomingMeetingsSection(),
                          const SizedBox(height: 16),
                          const EventsAndAlertsSection(),
                          const SizedBox(height: 16),
                          RecentContactsSection(
                            onOpenContacts: () => widget.onNavigateToTab(3),
                          ),
                          const SizedBox(height: 16),
                          AreaPlotSnapshotSection(
                            onOpenMap: widget.onOpenMapWithFilter,
                          ),
                        ],
                      );
                    }

                    if (width >= 1160) {
                      return Column(
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: LeadFinderSection(
                                  onOpenMap: () => widget.onNavigateToTab(1),
                                  onOpenContacts: () =>
                                      widget.onNavigateToTab(3),
                                ),
                              ),
                              const SizedBox(width: 16),
                              const Expanded(child: UpcomingMeetingsSection()),
                              const SizedBox(width: 16),
                              const Expanded(child: EventsAndAlertsSection()),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: RecentContactsSection(
                                  onOpenContacts: () =>
                                      widget.onNavigateToTab(3),
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: AreaPlotSnapshotSection(
                                  onOpenMap: widget.onOpenMapWithFilter,
                                ),
                              ),
                            ],
                          ),
                        ],
                      );
                    }

                    return Column(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: LeadFinderSection(
                                onOpenMap: () => widget.onNavigateToTab(1),
                                onOpenContacts: () =>
                                    widget.onNavigateToTab(3),
                              ),
                            ),
                            const SizedBox(width: 16),
                            const Expanded(child: UpcomingMeetingsSection()),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Expanded(child: EventsAndAlertsSection()),
                            const SizedBox(width: 16),
                            Expanded(
                              child: RecentContactsSection(
                                onOpenContacts: () =>
                                    widget.onNavigateToTab(3),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        AreaPlotSnapshotSection(
                          onOpenMap: widget.onOpenMapWithFilter,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        );
      },
    );
  }
}
