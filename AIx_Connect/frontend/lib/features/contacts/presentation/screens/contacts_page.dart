import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../../dashboard/presentation/providers/dashboard_provider.dart';
import '../../../scan_card/data/models/scan_card_models.dart';
import '../providers/contacts_provider.dart';

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key, this.onScanCardTap});

  final VoidCallback? onScanCardTap;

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

  Future<void> _deleteContact(SavedScannedContact contact) async {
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

    if (confirmed != true || !mounted) return;

    final ok = await context.read<ContactsProvider>().deleteContact(contact.id);
    if (!mounted) return;
    if (ok) {
      context.read<DashboardProvider>().loadDashboard(force: true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${contact.fullName} removed.'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  void _showContactDetails(SavedScannedContact contact) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor:
                      AppColors.indigoPrimary.withValues(alpha: 0.12),
                  child: Text(
                    contact.fullName.isNotEmpty
                        ? contact.fullName[0].toUpperCase()
                        : 'C',
                    style: const TextStyle(
                      color: AppColors.indigoPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        contact.fullName,
                        style: const TextStyle(
                          fontSize: 18.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (contact.designation.isNotEmpty ||
                          contact.company.isNotEmpty)
                        Text(
                          [contact.designation, contact.company]
                              .where((s) => s.isNotEmpty)
                              .join(' • '),
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            ...contact.phoneNumbers.map(
              (phone) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.phone_outlined,
                  color: AppColors.indigoPrimary,
                ),
                title: Text(phone),
                trailing: IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () => _copyValue('Phone', phone),
                ),
              ),
            ),
            if (contact.email.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.mail_outline_rounded,
                  color: AppColors.ceruleanAccent,
                ),
                title: Text(contact.email),
                trailing: IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () => _copyValue('Email', contact.email),
                ),
              ),
            if (contact.website.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.language_rounded,
                  color: AppColors.magentaRose,
                ),
                title: Text(contact.website),
                trailing: IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () => _copyValue('Website', contact.website),
                ),
              ),
            if (contact.address.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.location_on_outlined,
                  color: AppColors.success,
                ),
                title: Text(contact.address),
              ),
            if (contact.otherInfo.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.notes_rounded,
                  color: AppColors.textSecondary,
                ),
                title: Text(contact.otherInfo),
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  _deleteContact(contact);
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.error),
                ),
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Delete Contact'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ContactsProvider>();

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
                            'Scan a business card from the Scan Card tab to store phone numbers, company names, and details here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (widget.onScanCardTap != null) ...[
                            const SizedBox(height: 18),
                            ElevatedButton.icon(
                              onPressed: widget.onScanCardTap,
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 20),
                              ),
                              icon: const Icon(
                                Icons.document_scanner_outlined,
                                size: 18,
                              ),
                              label: const Text('Scan a Business Card'),
                            ),
                          ],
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
                      mainAxisExtent: 175,
                    ),
                    itemBuilder: (_, index) {
                      final contact = provider.contacts[index];
                      return _ContactCard(
                        contact: contact,
                        onTap: () => _showContactDetails(contact),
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
    this.onCopyPhone,
  });

  final SavedScannedContact contact;
  final VoidCallback onTap;
  final VoidCallback? onCopyPhone;

  @override
  Widget build(BuildContext context) {
    final primaryPhone =
        contact.phoneNumbers.isNotEmpty ? contact.phoneNumbers.first : '';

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
                  if (contact.isScannedCard)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.magentaRose.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'Scanned',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.magentaRose,
                        ),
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
                ),
            ],
          ),
        ),
      ),
    );
  }
}
