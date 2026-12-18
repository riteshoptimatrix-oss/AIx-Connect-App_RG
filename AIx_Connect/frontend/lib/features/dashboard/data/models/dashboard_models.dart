enum NetworkSearchFilter {
  profession('Profession', 'profession'),
  businessRequirements('Business Requirements', 'business_requirements'),
  location('Location', 'location');

  const NetworkSearchFilter(this.label, this.apiValue);
  final String label;
  final String apiValue;
}

class DashboardSummary {
  const DashboardSummary({
    required this.totalContacts,
    required this.newLeads,
    required this.todaysMeetings,
  });

  final int totalContacts;
  final int newLeads;
  final int todaysMeetings;

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    return DashboardSummary(
      totalContacts: (json['total_contacts'] as num?)?.toInt() ?? 0,
      newLeads: (json['new_leads'] as num?)?.toInt() ?? 0,
      todaysMeetings: (json['todays_meetings'] as num?)?.toInt() ?? 0,
    );
  }
}

class LeadItem {
  const LeadItem({
    required this.id,
    required this.name,
    required this.businessOrRole,
    required this.area,
    this.matchReason,
    this.isConnected = false,
  });

  final String id;
  final String name;
  final String businessOrRole;
  final String area;
  final String? matchReason;
  final bool isConnected;

  LeadItem copyWith({bool? isConnected}) {
    return LeadItem(
      id: id,
      name: name,
      businessOrRole: businessOrRole,
      area: area,
      matchReason: matchReason,
      isConnected: isConnected ?? this.isConnected,
    );
  }

  factory LeadItem.fromJson(Map<String, dynamic> json) {
    return LeadItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      businessOrRole: (json['business_or_role'] ?? '').toString(),
      area: (json['area'] ?? '').toString(),
      matchReason: json['match_reason']?.toString(),
      isConnected: json['is_connected'] as bool? ?? false,
    );
  }
}

class MeetingItem {
  const MeetingItem({
    required this.id,
    required this.title,
    required this.scheduledAt,
    this.contactName,
    this.contactDetail,
    this.isReminder = false,
  });

  final String id;
  final String title;
  final DateTime scheduledAt;
  final String? contactName;
  final String? contactDetail;
  final bool isReminder;

  factory MeetingItem.fromJson(Map<String, dynamic> json) {
    return MeetingItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      scheduledAt: DateTime.tryParse(
            (json['scheduled_at'] ?? '').toString(),
          ) ??
          DateTime.now(),
      contactName: json['contact_name']?.toString(),
      contactDetail: json['contact_detail']?.toString(),
      isReminder: json['is_reminder'] as bool? ?? false,
    );
  }
}

class EventAlertItem {
  const EventAlertItem({
    required this.id,
    required this.title,
    required this.category,
    required this.description,
    this.dateLabel,
  });

  final String id;
  final String title;
  final String category;
  final String description;
  final String? dateLabel;

  factory EventAlertItem.fromJson(Map<String, dynamic> json) {
    return EventAlertItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      category: (json['category'] ?? 'business_update').toString(),
      description: (json['description'] ?? '').toString(),
      dateLabel: json['date_label']?.toString(),
    );
  }
}

class RecentContactItem {
  const RecentContactItem({
    required this.id,
    required this.name,
    required this.businessOrProfession,
    required this.addedAt,
    this.isScannedCard = false,
  });

  final String id;
  final String name;
  final String businessOrProfession;
  final DateTime addedAt;
  final bool isScannedCard;

  factory RecentContactItem.fromJson(Map<String, dynamic> json) {
    return RecentContactItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      businessOrProfession:
          (json['business_or_profession'] ?? '').toString(),
      addedAt: DateTime.tryParse((json['added_at'] ?? '').toString()) ??
          DateTime.now(),
      isScannedCard: json['is_scanned_card'] as bool? ?? false,
    );
  }
}

class AreaPlotItem {
  const AreaPlotItem({
    required this.plotNo,
    required this.leadCount,
  });

  final String plotNo;
  final int leadCount;

  factory AreaPlotItem.fromJson(Map<String, dynamic> json) {
    return AreaPlotItem(
      plotNo: (json['plot_no'] ?? '').toString(),
      leadCount: (json['lead_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class AreaLeadSnapshot {
  const AreaLeadSnapshot({
    required this.areaName,
    required this.leadCount,
    this.plots = const [],
  });

  final String areaName;
  final int leadCount;
  final List<AreaPlotItem> plots;

  factory AreaLeadSnapshot.fromJson(Map<String, dynamic> json) {
    final rawPlots = json['plots'];
    final plots = rawPlots is List
        ? rawPlots
            .whereType<Map<String, dynamic>>()
            .map(AreaPlotItem.fromJson)
            .where((p) => p.plotNo.isNotEmpty)
            .toList()
        : const <AreaPlotItem>[];

    return AreaLeadSnapshot(
      areaName: (json['area_name'] ?? '').toString(),
      leadCount: (json['lead_count'] as num?)?.toInt() ?? 0,
      plots: plots,
    );
  }
}

class NetworkSearchResult {
  const NetworkSearchResult({
    required this.id,
    required this.name,
    required this.profession,
    this.businessRequirement,
    this.location,
  });

  final String id;
  final String name;
  final String profession;
  final String? businessRequirement;
  final String? location;

  factory NetworkSearchResult.fromJson(Map<String, dynamic> json) {
    return NetworkSearchResult(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      profession: (json['profession'] ?? '').toString(),
      businessRequirement: json['business_requirement']?.toString(),
      location: json['location']?.toString(),
    );
  }
}
