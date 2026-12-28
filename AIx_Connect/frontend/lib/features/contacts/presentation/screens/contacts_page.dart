import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/storage/secure_storage_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../dashboard/presentation/providers/dashboard_provider.dart';
import '../../../easyadserver/presentation/widgets/easyadserver_sync_helper.dart';
import '../../../leadfinder/presentation/widgets/leadfinder_sync_helper.dart';
import '../../../map/presentation/providers/map_provider.dart';
import '../../../qr/presentation/widgets/lead_qr_sheet.dart';
import '../../../scan_card/data/models/scan_card_models.dart';
import '../providers/contacts_provider.dart';
import 'add_contact_page.dart';
import 'import_export_contacts_page.dart';

class ContactsPage extends StatefulWidget {
  const ContactsPage({
    super.key,
    this.onScanCardTap,
    this.onOpenMapTab,
  });

  final VoidCallback? onScanCardTap;
  final VoidCallback? onOpenMapTab;

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<ContactsProvider>().loadContacts();
        readLeadFinderProviderSafely(context)?.loadStatus();
        readEasyAdServerProviderSafely(context)?.loadStatus();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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

  Future<void> _copyValue(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied: $value'),
        backgroundColor: AppColors.success,
      ),
    );
  }

  Future<void> _openAddContact() async {
    final created = await Navigator.of(context).push<SavedScannedContact>(
      MaterialPageRoute<SavedScannedContact>(
        builder: (_) => const AddContactPage(),
      ),
    );
    if (created != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${created.fullName} added to Contacts & Map.'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  void _openImportExportPage() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const ImportExportContactsPage(),
      ),
    );
  }

  Future<bool> _deleteContact(SavedScannedContact contact) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Contact'),
        content: Text('Remove ${contact.fullName} from your contacts?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return false;

    final ok = await context.read<ContactsProvider>().deleteContact(contact.id);
    if (!mounted) return false;
    if (ok) {
      context.read<DashboardProvider>().loadDashboard(force: true);
      try {
        context.read<MapProvider>().loadMapContacts(force: true);
      } catch (_) {}
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${contact.fullName} removed.'),
          backgroundColor: AppColors.success,
        ),
      );
    }
    return ok;
  }

  void _showContactDetails(SavedScannedContact contact) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _ContactDetailsPage(
          contact: contact,
          onCopy: _copyValue,
          onDelete: () => _deleteContact(contact),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ContactsProvider>();
    final lfProvider = watchLeadFinderProviderSafely(context);
    final easProvider = watchEasyAdServerProviderSafely(context);
    final hasLfAccess = lfProvider?.hasAccess ?? false;
    final hasEasAccess = easProvider?.hasAccess ?? false;
    final isSyncingLeads = lfProvider?.isSyncing ?? false;
    final isSyncingEas = easProvider?.isSyncing ?? false;

    if (provider.sessionExpired) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleSessionExpired();
      });
    }

    return LayoutBuilder(
      builder: (context, viewport) {
        final horizontalPadding = viewport.maxWidth >= 600 ? 24.0 : 16.0;
        final isWide = viewport.maxWidth >= 760;

        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: 18,
          ),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.contacts_outlined,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'My Contacts',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${provider.contacts.length} saved contact${provider.contacts.length == 1 ? '' : 's'}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.88),
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Import / Export (Excel & CSV)',
                        onPressed: _openImportExportPage,
                        icon: const Icon(
                          Icons.import_export_rounded,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Add contact manually',
                        onPressed: _openAddContact,
                        icon: const Icon(
                          Icons.person_add_alt_1_rounded,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh contacts',
                        onPressed: provider.isLoading
                            ? null
                            : () => provider.loadContacts(force: true),
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Material(
                  color: AppColors.surfaceWhite,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: AppColors.borderLight),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (value) =>
                          provider.loadContacts(force: true, query: value),
                      decoration: InputDecoration(
                        hintText:
                            'Search by name, company, phone number, or email...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_searchController.text.isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  provider.loadContacts(force: true, query: '');
                                  setState(() {});
                                },
                              ),
                            IconButton(
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                color: AppColors.indigoPrimary,
                              ),
                              onPressed: () => provider.loadContacts(
                                force: true,
                                query: _searchController.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final src in [
                        ('all', 'All'),
                        if (hasLfAccess ||
                            provider.contacts.any((c) => c.isLeadFinder))
                          ('leadfinder_agent', 'LeadFinderAgent'),
                        if (hasEasAccess ||
                            provider.contacts.any((c) => c.isEasyAdServer))
                          ('easyadserver', 'EasyAdServer'),
                        ('scanned_card', 'Scanned'),
                        ('manual', 'Manual'),
                        ('csv_import', 'Imported'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(src.$2),
                            selected: provider.leadSourceFilter == src.$1,
                            onSelected: (_) => provider.loadContacts(
                              force: true,
                              leadSource: src.$1,
                            ),
                          ),
                        ),
                      if (hasLfAccess)
                        OutlinedButton.icon(
                          onPressed: isSyncingLeads
                              ? null
                              : () => triggerLeadFinderLeadsSync(
                                    context,
                                    onOpenMap: widget.onOpenMapTab,
                                  ),
                          icon: isSyncingLeads
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.travel_explore_rounded,
                                  size: 16,
                                ),
                          label: Text(
                            isSyncingLeads
                                ? 'Syncing...'
                                : "LeadFinderAgent's Leads",
                          ),
                        ),
                      if (hasEasAccess) ...[
                        if (hasLfAccess) const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: isSyncingEas
                              ? null
                              : () => triggerEasyAdServerLeadsSync(
                                    context,
                                    onOpenMap: widget.onOpenMapTab,
                                  ),
                          icon: isSyncingEas
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.campaign_rounded, size: 16),
                          label: Text(
                            isSyncingEas ? 'Syncing...' : 'EasyAdServer Leads',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (provider.errorMessage != null) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.error.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      provider.errorMessage!,
                      style: const TextStyle(
                        color: AppColors.error,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
                if (provider.isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation<Color>(
                          AppColors.indigoPrimary,
                        ),
                      ),
                    ),
                  )
                else if (provider.contacts.isEmpty)
                  Material(
                    color: AppColors.surfaceWhite,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                      side: const BorderSide(color: AppColors.borderLight),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 40,
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.contact_page_outlined,
                            size: 44,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            provider.searchQuery.isNotEmpty
                                ? 'No contacts matched "${provider.searchQuery}"'
                                : 'No contacts saved yet',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Add contacts manually or scan a visiting card to see them in Contacts and on the Map.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            alignment: WrapAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _openAddContact,
                                icon: const Icon(
                                  Icons.person_add_alt_1_rounded,
                                  size: 18,
                                ),
                                label: const Text('Add Manually'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _openImportExportPage,
                                icon: const Icon(
                                  Icons.import_export_rounded,
                                  size: 18,
                                ),
                                label: const Text('Import Excel / CSV'),
                              ),
                              if (widget.onScanCardTap != null)
                                ElevatedButton.icon(
                                  onPressed: widget.onScanCardTap,
                                  style: ElevatedButton.styleFrom(
                                    minimumSize: const Size(0, 44),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.document_scanner_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Scan a Business Card'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                else if (isWide)
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: provider.contacts.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 14,
                      mainAxisSpacing: 14,
                      mainAxisExtent: 192,
                    ),
                    itemBuilder: (_, index) {
                      final contact = provider.contacts[index];
                      return _ContactCard(
                        contact: contact,
                        onTap: () => _showContactDetails(contact),
                        onShowQr: contact.effectiveShareUrl.isNotEmpty
                            ? () => showLeadQrSheet(
                                  context,
                                  fullName: contact.fullName,
                                  company: contact.company,
                                  plotAndArea: [contact.plotNo, contact.area]
                                      .where((s) => s.isNotEmpty)
                                      .join(' • '),
                                  shareUrl: contact.effectiveShareUrl,
                                )
                            : null,
                        onCopyPhone: contact.phoneNumbers.isNotEmpty
                            ? () => _copyValue(
                                  'Phone',
                                  contact.phoneNumbers.first,
                                )
                            : null,
                      );
                    },
                  )
                else
                  Column(
                    children: provider.contacts
                        .map(
                          (contact) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _ContactCard(
                              contact: contact,
                              onTap: () => _showContactDetails(contact),
                              onShowQr: contact.effectiveShareUrl.isNotEmpty
                                  ? () => showLeadQrSheet(
                                        context,
                                        fullName: contact.fullName,
                                        company: contact.company,
                                        plotAndArea: [
                                          contact.plotNo,
                                          contact.area,
                                        ].where((s) => s.isNotEmpty).join(' • '),
                                        shareUrl: contact.effectiveShareUrl,
                                      )
                                  : null,
                              onCopyPhone: contact.phoneNumbers.isNotEmpty
                                  ? () => _copyValue(
                                        'Phone',
                                        contact.phoneNumbers.first,
                                      )
                                  : null,
                            ),
                          ),
                        )
                        .toList(),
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

class _ContactCard extends StatelessWidget {
  const _ContactCard({
    required this.contact,
    required this.onTap,
    this.onShowQr,
    this.onCopyPhone,
  });

  final SavedScannedContact contact;
  final VoidCallback onTap;
  final VoidCallback? onShowQr;
  final VoidCallback? onCopyPhone;

  Color _sourceBadgeColor() {
    switch (contact.effectiveLeadSource) {
      case 'leadfinder_agent':
        return AppColors.indigoPrimary;
      case 'easyadserver':
        return AppColors.ceruleanAccent;
      case 'scanned_card':
        return AppColors.magentaRose;
      case 'csv_import':
        return AppColors.success;
      case 'shared_qr':
        return AppColors.amberGold;
      default:
        return AppColors.ceruleanAccent;
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryPhone =
        contact.phoneNumbers.isNotEmpty ? contact.phoneNumbers.first : '';
    final badgeColor = _sourceBadgeColor();

    return Material(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.borderLight),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor:
                        AppColors.indigoPrimary.withValues(alpha: 0.12),
                    child: Text(
                      contact.fullName.isNotEmpty
                          ? contact.fullName[0].toUpperCase()
                          : 'C',
                      style: const TextStyle(
                        color: AppColors.indigoPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          contact.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (contact.company.isNotEmpty ||
                            contact.designation.isNotEmpty)
                          Text(
                            [contact.designation, contact.company]
                                .where((s) => s.isNotEmpty)
                                .join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (contact.isLeadFinder || contact.isEasyAdServer) ...[
                          Icon(
                            contact.isEasyAdServer
                                ? Icons.campaign_rounded
                                : Icons.auto_awesome_rounded,
                            size: 11,
                            color: badgeColor,
                          ),
                          const SizedBox(width: 3),
                        ],
                        Text(
                          contact.sourceDisplayLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: badgeColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (primaryPhone.isNotEmpty)
                Row(
                  children: [
                    const Icon(
                      Icons.phone_outlined,
                      size: 16,
                      color: AppColors.indigoPrimary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        primaryPhone,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (onCopyPhone != null)
                      IconButton(
                        tooltip: 'Copy phone',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.copy_rounded,
                          size: 16,
                          color: AppColors.textSecondary,
                        ),
                        onPressed: onCopyPhone,
                      ),
                    if (onShowQr != null)
                      IconButton(
                        tooltip: 'Card QR Code',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.qr_code_2_rounded,
                          size: 20,
                          color: AppColors.indigoPrimary,
                        ),
                        onPressed: onShowQr,
                      ),
                  ],
                ),
              if (contact.email.isNotEmpty)
                Row(
                  children: [
                    const Icon(
                      Icons.mail_outline_rounded,
                      size: 16,
                      color: AppColors.ceruleanAccent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        contact.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                )
              else if (contact.address.isNotEmpty || contact.area.isNotEmpty)
                Row(
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      size: 16,
                      color: AppColors.success,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        contact.address.isNotEmpty
                            ? contact.address
                            : contact.area,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContactDetailsPage extends StatelessWidget {
  const _ContactDetailsPage({
    required this.contact,
    required this.onCopy,
    required this.onDelete,
  });

  final SavedScannedContact contact;
  final Future<void> Function(String label, String value) onCopy;
  final Future<bool> Function() onDelete;

  @override
  Widget build(BuildContext context) {
    final subtitle = [contact.designation, contact.company]
        .where((s) => s.isNotEmpty)
        .join(' • ');

    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surfaceWhite,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Contact Details',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: AppColors.textPrimary,
          ),
        ),
        actions: [
          if (contact.effectiveShareUrl.isNotEmpty)
            IconButton(
              tooltip: 'Card QR Code',
              icon: const Icon(
                Icons.qr_code_2_rounded,
                color: AppColors.indigoPrimary,
              ),
              onPressed: () => showLeadQrSheet(
                context,
                fullName: contact.fullName,
                company: contact.company,
                plotAndArea: [contact.plotNo, contact.area]
                    .where((s) => s.isNotEmpty)
                    .join(' • '),
                shareUrl: contact.effectiveShareUrl,
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: (contact.isLeadFinder
                          ? AppColors.indigoPrimary
                          : contact.isScannedCard
                              ? AppColors.magentaRose
                              : AppColors.ceruleanAccent)
                      .withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  contact.sourceDisplayLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: contact.isLeadFinder
                        ? AppColors.indigoPrimary
                        : contact.isScannedCard
                            ? AppColors.magentaRose
                            : AppColors.ceruleanAccent,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: BrandBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 30,
                        backgroundColor: Colors.white.withValues(alpha: 0.22),
                        child: Text(
                          contact.fullName.isNotEmpty
                              ? contact.fullName[0].toUpperCase()
                              : 'C',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              contact.fullName,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            if (subtitle.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                subtitle,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: Colors.white.withValues(alpha: 0.88),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (contact.hasCardImage) ...[
                  const SizedBox(height: 16),
                  _StoredCardImageSection(cardImageUrl: contact.cardImageUrl),
                ],
                const SizedBox(height: 16),
                Material(
                  color: AppColors.surfaceWhite,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: const BorderSide(color: AppColors.borderLight),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Column(
                      children: [
                        _DetailInfoTile(
                          icon: contact.isLeadFinder
                              ? Icons.auto_awesome_rounded
                              : Icons.label_outline_rounded,
                          iconColor: AppColors.indigoPrimary,
                          label: 'Lead Source',
                          value: contact.leadCategory.isNotEmpty
                              ? '${contact.sourceDisplayLabel} • ${contact.leadCategory}'
                              : contact.sourceDisplayLabel,
                        ),
                        ...contact.phoneNumbers.map(
                          (phone) => _DetailInfoTile(
                            icon: Icons.phone_outlined,
                            iconColor: AppColors.indigoPrimary,
                            label: 'Phone',
                            value: phone,
                            onCopy: () => onCopy('Phone', phone),
                          ),
                        ),
                        if (contact.email.isNotEmpty)
                          _DetailInfoTile(
                            icon: Icons.mail_outline_rounded,
                            iconColor: AppColors.ceruleanAccent,
                            label: 'Email',
                            value: contact.email,
                            onCopy: () => onCopy('Email', contact.email),
                          ),
                        if (contact.website.isNotEmpty)
                          _DetailInfoTile(
                            icon: Icons.language_rounded,
                            iconColor: AppColors.magentaRose,
                            label: 'Website',
                            value: contact.website,
                            onCopy: () => onCopy('Website', contact.website),
                          ),
                        if (contact.address.isNotEmpty)
                          _DetailInfoTile(
                            icon: Icons.location_on_outlined,
                            iconColor: AppColors.success,
                            label: 'Address',
                            value: contact.address,
                            onCopy: () => onCopy('Address', contact.address),
                          ),
                        if (contact.plotNo.isNotEmpty || contact.area.isNotEmpty)
                          _DetailInfoTile(
                            icon: Icons.pin_drop_outlined,
                            iconColor: AppColors.indigoPrimary,
                            label: 'Plot / Area',
                            value: [contact.plotNo, contact.area]
                                .where((s) => s.isNotEmpty)
                                .join(' • '),
                          ),
                        if (contact.mapUrl.isNotEmpty)
                          _DetailInfoTile(
                            icon: Icons.map_outlined,
                            iconColor: AppColors.ceruleanAccent,
                            label: 'Google Maps Link',
                            value: contact.mapUrl,
                            onCopy: () => onCopy('Map URL', contact.mapUrl),
                          ),
                        if (contact.otherInfo.isNotEmpty)
                          _DetailInfoTile(
                            icon: Icons.notes_rounded,
                            iconColor: AppColors.textSecondary,
                            label: 'Notes',
                            value: contact.otherInfo,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final deleted = await onDelete();
                      if (deleted && context.mounted) {
                        Navigator.of(context).pop();
                      }
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      side: const BorderSide(color: AppColors.error),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text(
                      'Delete Contact',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailInfoTile extends StatelessWidget {
  const _DetailInfoTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.onCopy,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 19, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                SelectableText(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textPrimary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          if (onCopy != null)
            IconButton(
              tooltip: 'Copy $label',
              icon: const Icon(
                Icons.copy_rounded,
                size: 18,
                color: AppColors.textSecondary,
              ),
              onPressed: onCopy,
            ),
        ],
      ),
    );
  }
}

class _StoredCardImageSection extends StatelessWidget {
  const _StoredCardImageSection({required this.cardImageUrl});

  final String cardImageUrl;

  @override
  Widget build(BuildContext context) {
    final resolvedUrl = AppConfig.resolveUrl(cardImageUrl);
    return Material(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.borderLight),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: const [
                Icon(
                  Icons.credit_card_rounded,
                  size: 18,
                  color: AppColors.indigoPrimary,
                ),
                SizedBox(width: 8),
                Text(
                  'Scanned Business Card',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                Spacer(),
                Text(
                  'Tap to zoom',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FutureBuilder<String?>(
              future: SecureStorageService().getAccessToken(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const SizedBox(
                    height: 150,
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  );
                }
                final token = snapshot.data;
                final headers = token != null && token.isNotEmpty
                    ? <String, String>{'Authorization': 'Bearer $token'}
                    : null;
                return GestureDetector(
                  onTap: () => _showZoomDialog(context, resolvedUrl, headers),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 200),
                      color: AppColors.surfaceSubtle,
                      child: Image.network(
                        resolvedUrl,
                        headers: headers,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const SizedBox(
                          height: 110,
                          child: Center(
                            child: Text(
                              'Card image unavailable',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showZoomDialog(
    BuildContext context,
    String resolvedUrl,
    Map<String, String>? headers,
  ) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.0,
              child: Center(
                child: Image.network(
                  resolvedUrl,
                  headers: headers,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black54,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
