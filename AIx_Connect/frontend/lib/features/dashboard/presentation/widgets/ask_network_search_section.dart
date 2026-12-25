import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../data/models/dashboard_models.dart';
import '../providers/dashboard_provider.dart';
import 'dashboard_section_card.dart';

class AskNetworkSearchSection extends StatefulWidget {
  const AskNetworkSearchSection({super.key});

  @override
  State<AskNetworkSearchSection> createState() =>
      _AskNetworkSearchSectionState();
}

class _AskNetworkSearchSectionState extends State<AskNetworkSearchSection> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submitSearch() {
    FocusScope.of(context).unfocus();
    context.read<DashboardProvider>().searchNetwork(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DashboardProvider>();

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DashboardSectionHeader(
            title: 'Ask My Network',
            icon: Icons.travel_explore_rounded,
            accentColor: AppColors.ceruleanAccent,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _submitSearch(),
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.surfaceSubtle.withValues(alpha: 0.72),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 13,
              ),
              hintText:
                  'Search by ${provider.searchFilter.label.toLowerCase()}...',
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: AppColors.textSecondary,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide(
                  color: AppColors.borderLight.withValues(alpha: 0.9),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide(
                  color: AppColors.borderLight.withValues(alpha: 0.9),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: const BorderSide(
                  color: AppColors.indigoPrimary,
                  width: 1.4,
                ),
              ),
              suffixIcon: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_controller.text.isNotEmpty)
                      IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _controller.clear();
                          provider.searchNetwork('');
                          setState(() {});
                        },
                      ),
                    Material(
                      color: AppColors.indigoPrimary.withValues(alpha: 0.12),
                      shape: const CircleBorder(),
                      child: InkWell(
                        onTap: _submitSearch,
                        customBorder: const CircleBorder(),
                        child: const SizedBox(
                          width: 34,
                          height: 34,
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            size: 18,
                            color: AppColors.indigoPrimary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: NetworkSearchFilter.values.map((filter) {
              final selected = provider.searchFilter == filter;
              return ChoiceChip(
                label: Text(filter.label),
                selected: selected,
                shape: const StadiumBorder(),
                showCheckmark: false,
                backgroundColor: AppColors.surfaceSubtle.withValues(alpha: 0.7),
                selectedColor: AppColors.indigoPrimary.withValues(alpha: 0.12),
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? AppColors.indigoPrimary
                      : AppColors.textSecondary,
                ),
                side: BorderSide(
                  color: selected
                      ? AppColors.indigoPrimary.withValues(alpha: 0.35)
                      : AppColors.borderLight.withValues(alpha: 0.8),
                  width: 0.8,
                ),
                onSelected: (_) => provider.setSearchFilter(filter),
              );
            }).toList(),
          ),
          if (provider.isSearching) ...[
            const SizedBox(height: 12),
            const DashboardLoadingBlock(),
          ] else if (provider.searchQuery.isNotEmpty) ...[
            const SizedBox(height: 14),
            if (!provider.searchAvailable)
              const DashboardEmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Network search API unavailable',
                subtitle:
                    'No network search endpoint is active on the backend yet.',
              )
            else if (provider.searchError != null)
              DashboardEmptyState(
                icon: Icons.error_outline_rounded,
                title: 'Search failed',
                subtitle: provider.searchError!,
              )
            else if (provider.searchResults.isEmpty)
              DashboardEmptyState(
                icon: Icons.search_off_rounded,
                title: 'No matching contacts found',
                subtitle:
                    'No results matched "${provider.searchQuery}" under ${provider.searchFilter.label}.',
              )
            else
              Column(
                children: provider.searchResults
                    .map(
                      (item) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor:
                              AppColors.indigoPrimary.withValues(alpha: 0.10),
                          child: Text(
                            item.name.isNotEmpty
                                ? item.name[0].toUpperCase()
                                : '?',
                            style: const TextStyle(
                              color: AppColors.indigoPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        title: Text(
                          item.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          [
                            item.profession,
                            if (item.location != null &&
                                item.location!.isNotEmpty)
                              item.location!,
                          ].join(' • '),
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
          ],
        ],
      ),
    );
  }
}
