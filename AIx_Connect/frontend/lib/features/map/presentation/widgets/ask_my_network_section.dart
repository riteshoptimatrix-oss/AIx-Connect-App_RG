import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../media/data/models/company_media_models.dart';
import '../../../media/presentation/widgets/company_media_widgets.dart';
import '../../data/models/map_models.dart';
import '../providers/map_provider.dart';

class AskMyNetworkCard extends StatelessWidget {
  const AskMyNetworkCard({
    super.key,
    required this.controller,
    required this.isExpanded,
    required this.isSearching,
    required this.onToggleExpand,
    required this.onSubmitSearch,
    required this.onClearSearch,
  });

  final TextEditingController controller;
  final bool isExpanded;
  final bool isSearching;
  final VoidCallback onToggleExpand;
  final ValueChanged<String> onSubmitSearch;
  final VoidCallback onClearSearch;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 6, 14, 4),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.indigoPrimary.withValues(alpha: 0.24),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.indigoPrimary.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onToggleExpand,
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.hub_outlined,
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Ask My Network',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (isExpanded)
                          const Text(
                            'Find the right people, businesses, vendors, buyers, and service providers within your network.',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    tooltip: isExpanded ? 'Collapse' : 'Expand Ask My Network',
                    icon: Icon(
                      isExpanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: AppColors.indigoPrimary,
                    ),
                    onPressed: onToggleExpand,
                  ),
                ],
              ),
            ),
            if (isExpanded) ...[
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, constraints) {
                  final input = ValueListenableBuilder<TextEditingValue>(
                    valueListenable: controller,
                    builder: (_, value, _) => TextField(
                      controller: controller,
                      textInputAction: TextInputAction.search,
                      onSubmitted: onSubmitSearch,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText:
                            'Search by business, profession, requirement, location, or group...',
                        prefixIcon: const Icon(
                          Icons.travel_explore_rounded,
                          size: 20,
                          color: AppColors.indigoPrimary,
                        ),
                        suffixIcon: value.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Clear query',
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: onClearSearch,
                              )
                            : null,
                      ),
                    ),
                  );

                  final searchBtn = FilledButton.icon(
                    onPressed:
                        isSearching ? null : () => onSubmitSearch(controller.text),
                    icon: isSearching
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.search_rounded, size: 18),
                    label: const Text('Search'),
                  );

                  if (constraints.maxWidth < 380) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        input,
                        const SizedBox(height: 8),
                        searchBtn,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: input),
                      const SizedBox(width: 8),
                      searchBtn,
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class AskMyNetworkResultsView extends StatelessWidget {
  const AskMyNetworkResultsView({
    super.key,
    required this.provider,
    required this.onBackToMap,
    this.onShowAllOnMap,
    this.onShowItemOnMap,
    this.onMessageConnection,
  });

  final MapProvider provider;
  final VoidCallback onBackToMap;
  final VoidCallback? onShowAllOnMap;
  final ValueChanged<AskNetworkDirectoryItem>? onShowItemOnMap;
  final ValueChanged<AskNetworkDirectoryItem>? onMessageConnection;

  Future<void> _callPhone(BuildContext context, String phone) async {
    final cleaned = phone.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return;
    final launched = await launchUrl(Uri(scheme: 'tel', path: cleaned));
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to open phone dialer.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _openExternalUrl(BuildContext context, String rawUrl) async {
    final normalized =
        rawUrl.contains('://') ? rawUrl.trim() : 'https://${rawUrl.trim()}';
    final uri = Uri.tryParse(normalized);
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to open link.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _showProfileSheet(BuildContext context, AskNetworkDirectoryItem item) {
    showCompanyProfileMediaSheet(
      context,
      ownerUserId: item.isConnection ? item.userId : null,
      contactId: item.isConnection ? null : item.id,
      allowUploadToContact: !item.isConnection,
      initialProfile: CompanyProfileSummaryModel(
        ownerUserId: item.userId ?? '',
        contactId: item.isConnection ? null : item.id,
        sourceType: item.sourceType,
        contactName: item.contactName,
        businessName: item.businessName,
        username: item.username,
        headline: item.profession,
        businessCategories: item.businessCategories,
        mobileNumber: item.mobileNumber,
        additionalMobileNumbers: item.additionalMobileNumbers,
        businessAddress: item.displayAddress,
        area: item.area,
        plotNo: item.plotNo,
        website: item.website,
        email: item.email,
        googleMapsLink: item.googleMapsLink,
      ),
      onMessageTap: item.isConnection &&
              item.userId != null &&
              onMessageConnection != null
          ? () => onMessageConnection!(item)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final results = provider.askNetworkResults;
    final resp = provider.askNetworkResponse;

    return Column(
      children: [
        Container(
          color: AppColors.surfaceSubtle,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  provider.isAskingNetwork
                      ? 'Searching your network...'
                      : '${results.length} result${results.length == 1 ? '' : 's'} for "${provider.askNetworkQuery}"'
                          '${(resp?.interpretedLocation ?? '').isNotEmpty ? ' • ${resp!.interpretedLocation}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (results.isNotEmpty && onShowAllOnMap != null)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onShowAllOnMap,
                  icon: const Icon(Icons.place_outlined, size: 16),
                  label: const Text('Show on Map'),
                ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: onBackToMap,
                icon: const Icon(Icons.map_outlined, size: 16),
                label: const Text('Back to Map'),
              ),
            ],
          ),
        ),
        Expanded(
          child: provider.isAskingNetwork
              ? const Center(child: CircularProgressIndicator())
              : provider.askNetworkError != null
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 42,
                              color: AppColors.error,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              provider.askNetworkError!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () => provider.searchAskNetwork(
                                provider.askNetworkQuery,
                              ),
                              child: const Text('Retry Search'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : results.isEmpty
                      ? SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.search_off_rounded,
                                  size: 44,
                                  color: AppColors.textMuted,
                                ),
                                const SizedBox(height: 10),
                                const Text(
                                  'No matching businesses or contacts found',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Try searching another category, business name, location, or grow your connected network for "${provider.askNetworkQuery}".',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
                          itemCount: results.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            final item = results[idx];
                            return _AskNetworkResultCard(
                              item: item,
                              onViewProfile: () =>
                                  _showProfileSheet(context, item),
                              onPinToMap: onShowItemOnMap != null
                                  ? () => onShowItemOnMap!(item)
                                  : null,
                              onCall: item.mobileNumber.isNotEmpty
                                  ? () =>
                                      _callPhone(context, item.mobileNumber)
                                  : null,
                              onVisitWebsite: item.website.isNotEmpty
                                  ? () =>
                                      _openExternalUrl(context, item.website)
                                  : null,
                              onViewMap: item.googleMapsLink.isNotEmpty
                                  ? () => _openExternalUrl(
                                        context,
                                        item.googleMapsLink,
                                      )
                                  : null,
                            );
                          },
                        ),
        ),
      ],
    );
  }
}

class _AskNetworkResultCard extends StatelessWidget {
  const _AskNetworkResultCard({
    required this.item,
    required this.onViewProfile,
    this.onPinToMap,
    this.onCall,
    this.onVisitWebsite,
    this.onViewMap,
  });

  final AskNetworkDirectoryItem item;
  final VoidCallback onViewProfile;
  final VoidCallback? onPinToMap;
  final VoidCallback? onCall;
  final VoidCallback? onVisitWebsite;
  final VoidCallback? onViewMap;

  @override
  Widget build(BuildContext context) {
    final categoryLabel = item.businessCategories.isNotEmpty
        ? item.businessCategories.join(' • ')
        : item.profession;

    return Material(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.borderLight),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: AppColors.indigoPrimary.withValues(alpha: 0.12),
                  child: Text(
                    item.contactName.isNotEmpty
                        ? item.contactName[0].toUpperCase()
                        : 'B',
                    style: const TextStyle(
                      color: AppColors.indigoPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.contactName,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (item.businessName.isNotEmpty)
                        Text(
                          item.businessName,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.indigoPrimary,
                          ),
                        ),
                      if (categoryLabel.isNotEmpty)
                        Text(
                          categoryLabel,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: (item.isConnection
                            ? AppColors.success
                            : AppColors.ceruleanAccent)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    item.isConnection ? 'Connected' : 'Contact',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: item.isConnection
                          ? AppColors.success
                          : AppColors.ceruleanAccent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (item.mobileNumber.isNotEmpty)
              _CardInfoLine(
                icon: Icons.phone_outlined,
                text: item.mobileNumber,
              ),
            if (item.displayAddress.isNotEmpty)
              _CardInfoLine(
                icon: Icons.location_on_outlined,
                text: item.displayAddress,
              ),
            if (item.website.isNotEmpty)
              _CardInfoLine(
                icon: Icons.language_rounded,
                text: item.website,
              ),
            if (item.googleMapsLink.isNotEmpty)
              _CardInfoLine(
                icon: Icons.map_outlined,
                text: item.googleMapsLink,
                isLink: true,
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: onViewProfile,
                  icon: const Icon(Icons.person_outline_rounded, size: 16),
                  label: Text(
                    item.mediaCount > 0
                        ? 'View Profile & Media (${item.mediaCount})'
                        : 'View Profile',
                  ),
                ),
                if (onPinToMap != null)
                  OutlinedButton.icon(
                    onPressed: onPinToMap,
                    icon: const Icon(Icons.place_outlined, size: 16),
                    label: const Text('Pin on Map'),
                  ),
                if (onCall != null)
                  OutlinedButton.icon(
                    onPressed: onCall,
                    icon: const Icon(Icons.call_outlined, size: 16),
                    label: const Text('Call'),
                  ),
                if (onVisitWebsite != null)
                  OutlinedButton.icon(
                    onPressed: onVisitWebsite,
                    icon: const Icon(Icons.language_rounded, size: 16),
                    label: const Text('Visit Website'),
                  ),
                if (onViewMap != null)
                  OutlinedButton.icon(
                    onPressed: onViewMap,
                    icon: const Icon(Icons.map_outlined, size: 16),
                    label: const Text('View Location on Google Maps'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CardInfoLine extends StatelessWidget {
  const _CardInfoLine({
    required this.icon,
    required this.text,
    this.isLink = false,
  });

  final IconData icon;
  final String text;
  final bool isLink;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: AppColors.textSecondary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: isLink ? AppColors.ceruleanAccent : AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}


