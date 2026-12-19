import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/widgets/brand_background.dart';
import '../../../auth/presentation/widgets/brand_button.dart';
import '../../../connections/presentation/providers/connections_provider.dart';
import '../providers/meetings_provider.dart';

class CreateMeetingPage extends StatefulWidget {
  const CreateMeetingPage({super.key});

  @override
  State<CreateMeetingPage> createState() => _CreateMeetingPageState();
}

class _CreateMeetingPageState extends State<CreateMeetingPage> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _locationController = TextEditingController();
  final _capacityController = TextEditingController();
  final _searchConnController = TextEditingController();

  String _meetingType = 'online';
  DateTime _scheduledAt = DateTime.now().add(const Duration(hours: 2));
  int _durationMinutes = 30;
  bool _inviteAll = false;
  final Set<String> _selectedIds = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<ConnectionsProvider>().refreshAll();
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    _capacityController.dispose();
    _searchConnController.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledAt,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365 * 2)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledAt),
    );
    if (!mounted) return;
    setState(() {
      _scheduledAt = DateTime(
        date.year,
        date.month,
        date.day,
        time?.hour ?? _scheduledAt.hour,
        time?.minute ?? _scheduledAt.minute,
      );
    });
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final capacity = int.tryParse(_capacityController.text.trim());
    final provider = context.read<MeetingsProvider>();
    final created = await provider.createMeeting(
      title: _titleController.text.trim(),
      description: _descriptionController.text.trim(),
      meetingType: _meetingType,
      locationOrLink: _locationController.text.trim(),
      scheduledAt: _scheduledAt,
      durationMinutes: _durationMinutes,
      maxParticipants: capacity,
      invitedUserIds: _inviteAll ? const [] : _selectedIds.toList(),
      inviteAllConnections: _inviteAll,
    );
    if (!mounted) return;
    if (created != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Meeting scheduled! ${created.pendingCount} invitation${created.pendingCount == 1 ? '' : 's'} sent.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
      Navigator.of(context).pop(created);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(provider.errorMessage ?? 'Could not schedule meeting.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSaving = context.watch<MeetingsProvider>().isSaving;
    final connections = context.watch<ConnectionsProvider>().connections;
    final query = _searchConnController.text.trim().toLowerCase();
    final filteredConnections = query.isEmpty
        ? connections
        : connections
            .where(
              (c) =>
                  c.user.fullName.toLowerCase().contains(query) ||
                  c.user.username.toLowerCase().contains(query),
            )
            .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Schedule Meeting'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(3),
          child: BrandSpectrumBar(height: 3),
        ),
      ),
      body: BrandBackground(
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceWhite,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: AppColors.borderLight),
                          boxShadow: AppColors.softShadow(blur: 16, y: 6),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              controller: _titleController,
                              decoration: const InputDecoration(
                                labelText: 'Meeting Title *',
                                hintText: 'e.g. Product Sync with Partners',
                                prefixIcon: Icon(Icons.groups_rounded),
                              ),
                              validator: (v) => (v ?? '').trim().length < 2
                                  ? 'Please enter a meeting title.'
                                  : null,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _descriptionController,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                labelText: 'Agenda / Description',
                                prefixIcon: Icon(Icons.notes_rounded),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8,
                              children: [
                                ChoiceChip(
                                  label: const Text('Online'),
                                  selected: _meetingType == 'online',
                                  onSelected: (_) =>
                                      setState(() => _meetingType = 'online'),
                                ),
                                ChoiceChip(
                                  label: const Text('In-Person'),
                                  selected: _meetingType == 'in_person',
                                  onSelected: (_) => setState(
                                    () => _meetingType = 'in_person',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _locationController,
                              decoration: InputDecoration(
                                labelText: _meetingType == 'online'
                                    ? 'Meeting Link'
                                    : 'Location / Address',
                                hintText: _meetingType == 'online'
                                    ? 'https://meet.google.com/...'
                                    : 'Office room, venue, or address',
                                prefixIcon: Icon(
                                  _meetingType == 'online'
                                      ? Icons.videocam_outlined
                                      : Icons.location_on_outlined,
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: _pickDateTime,
                                    icon: const Icon(
                                      Icons.schedule_rounded,
                                      size: 17,
                                    ),
                                    label: Text(
                                      '${_scheduledAt.day}/${_scheduledAt.month}/${_scheduledAt.year} ${_scheduledAt.hour.toString().padLeft(2, '0')}:${_scheduledAt.minute.toString().padLeft(2, '0')}',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                DropdownButton<int>(
                                  value: _durationMinutes,
                                  items: const [15, 30, 45, 60, 90, 120]
                                      .map(
                                        (m) => DropdownMenuItem(
                                          value: m,
                                          child: Text('$m min'),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _durationMinutes = v);
                                    }
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _capacityController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Max Participants (Optional)',
                                hintText: 'Leave empty for unlimited',
                                prefixIcon: Icon(Icons.group_outlined),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceWhite,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: AppColors.borderLight),
                          boxShadow: AppColors.softShadow(blur: 16, y: 6),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Invite Connections (${connections.length})',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Switch(
                                  value: _inviteAll,
                                  onChanged: (v) =>
                                      setState(() => _inviteAll = v),
                                ),
                                const Text(
                                  'All',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                            if (!_inviteAll) ...[
                              const SizedBox(height: 10),
                              TextField(
                                controller: _searchConnController,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  hintText: 'Filter eligible connections...',
                                  prefixIcon: Icon(Icons.search_rounded),
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (filteredConnections.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12),
                                  child: Text(
                                    'No matching connections found.',
                                    style: TextStyle(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                )
                              else
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxHeight: 240),
                                  child: ListView.builder(
                                    shrinkWrap: true,
                                    itemCount: filteredConnections.length,
                                    itemBuilder: (_, i) {
                                      final u = filteredConnections[i].user;
                                      return CheckboxListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        value: _selectedIds.contains(u.id),
                                        title: Text(u.fullName),
                                        subtitle: u.username.isNotEmpty
                                            ? Text('@${u.username}')
                                            : null,
                                        onChanged: (v) => setState(() {
                                          if (v == true) {
                                            _selectedIds.add(u.id);
                                          } else {
                                            _selectedIds.remove(u.id);
                                          }
                                        }),
                                      );
                                    },
                                  ),
                                ),
                            ] else
                              const Padding(
                                padding: EdgeInsets.only(top: 6),
                                child: Text(
                                  'All eligible connections will be invited as Pending and receive a notification.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.indigoPrimary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      BrandButton(
                        label: 'Schedule Meeting & Send Invites',
                        isLoading: isSaving,
                        onPressed: _submit,
                      ),
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
