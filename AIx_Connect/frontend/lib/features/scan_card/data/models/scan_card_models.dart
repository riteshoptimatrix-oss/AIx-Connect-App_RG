import '../../../../core/config/app_config.dart';

class ScanCardExtractResult {
  const ScanCardExtractResult({
    this.fullName = '',
    this.company = '',
    this.designation = '',
    this.phoneNumbers = const [],
    this.email = '',
    this.website = '',
    this.address = '',
    this.otherInfo = '',
    this.area = '',
    this.plotNo = '',
    this.rawFrontText = '',
    this.rawBackText = '',
  });

  final String fullName;
  final String company;
  final String designation;
  final List<String> phoneNumbers;
  final String email;
  final String website;
  final String address;
  final String otherInfo;
  final String area;
  final String plotNo;
  final String rawFrontText;
  final String rawBackText;

  factory ScanCardExtractResult.fromJson(Map<String, dynamic> json) {
    final rawPhones = json['phone_numbers'];
    final phones = rawPhones is List
        ? rawPhones.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : <String>[];

    return ScanCardExtractResult(
      fullName: (json['full_name'] ?? '').toString(),
      company: (json['company'] ?? '').toString(),
      designation: (json['designation'] ?? '').toString(),
      phoneNumbers: phones,
      email: (json['email'] ?? '').toString(),
      website: (json['website'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      otherInfo: (json['other_info'] ?? '').toString(),
      area: (json['area'] ?? '').toString(),
      plotNo: (json['plot_no'] ?? '').toString(),
      rawFrontText: (json['raw_front_text'] ?? '').toString(),
      rawBackText: (json['raw_back_text'] ?? '').toString(),
    );
  }
}

class SavedScannedContact {
  const SavedScannedContact({
    required this.id,
    required this.userId,
    required this.fullName,
    this.company = '',
    this.designation = '',
    this.phoneNumbers = const [],
    this.email = '',
    this.website = '',
    this.address = '',
    this.otherInfo = '',
    this.area = '',
    this.plotNo = '',
    this.latitude,
    this.longitude,
    this.mapUrl = '',
    this.locationPrecision = '',
    this.locationSource = '',
    this.isScannedCard = true,
    this.leadSource = '',
    this.externalLeadId = '',
    this.leadCategory = '',
    this.syncedAt,
    this.shareToken = '',
    this.shareUrl = '',
    this.cardImageUrl = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String fullName;
  final String company;
  final String designation;
  final List<String> phoneNumbers;
  final String email;
  final String website;
  final String address;
  final String otherInfo;
  final String area;
  final String plotNo;
  final double? latitude;
  final double? longitude;
  final String mapUrl;
  final String locationPrecision;
  final String locationSource;
  final bool isScannedCard;
  final String leadSource;
  final String externalLeadId;
  final String leadCategory;
  final DateTime? syncedAt;
  final String shareToken;
  final String shareUrl;
  final String cardImageUrl;
  final DateTime createdAt;

  bool get hasCardImage => cardImageUrl.isNotEmpty;

  String get effectiveLeadSource {
    if (leadSource.isNotEmpty) return leadSource;
    return isScannedCard ? 'scanned_card' : 'manual';
  }

  bool get isLeadFinder => effectiveLeadSource == 'leadfinder_agent';
  bool get isEasyAdServer => effectiveLeadSource == 'easyadserver';

  String get sourceDisplayLabel {
    switch (effectiveLeadSource) {
      case 'leadfinder_agent':
        return 'LeadFinderAgent';
      case 'easyadserver':
        return 'EasyAdServer';
      case 'scanned_card':
        return 'Scanned';
      case 'csv_import':
        return 'Imported';
      case 'shared_qr':
        return 'QR Lead';
      case 'manual':
      default:
        return 'Manual';
    }
  }

  String get effectiveShareUrl {
    if (shareUrl.isNotEmpty) return shareUrl;
    if (shareToken.isEmpty) return '';
    return '${AppConfig.publicBaseUrl}/lead/$shareToken';
  }
  final DateTime updatedAt;

  bool get hasCoordinates => latitude != null && longitude != null;

  factory SavedScannedContact.fromJson(Map<String, dynamic> json) {
    final rawPhones = json['phone_numbers'];
    final phones = rawPhones is List
        ? rawPhones.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : <String>[];

    final rawLat = json['latitude'];
    final rawLng = json['longitude'];
    final rawSyncedAt = json['synced_at'];

    return SavedScannedContact(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      fullName: (json['full_name'] ?? '').toString(),
      company: (json['company'] ?? '').toString(),
      designation: (json['designation'] ?? '').toString(),
      phoneNumbers: phones,
      email: (json['email'] ?? '').toString(),
      website: (json['website'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      otherInfo: (json['other_info'] ?? '').toString(),
      area: (json['area'] ?? '').toString(),
      plotNo: (json['plot_no'] ?? '').toString(),
      latitude: rawLat is num ? rawLat.toDouble() : null,
      longitude: rawLng is num ? rawLng.toDouble() : null,
      mapUrl: (json['map_url'] ?? '').toString(),
      locationPrecision: (json['location_precision'] ?? '').toString(),
      locationSource: (json['location_source'] ?? '').toString(),
      isScannedCard: json['is_scanned_card'] as bool? ?? true,
      leadSource: (json['lead_source'] ?? '').toString(),
      externalLeadId: (json['external_lead_id'] ?? '').toString(),
      leadCategory: (json['lead_category'] ?? '').toString(),
      syncedAt:
          rawSyncedAt is String ? DateTime.tryParse(rawSyncedAt) : null,
      shareToken: (json['share_token'] ?? '').toString(),
      shareUrl: (json['share_url'] ?? '').toString(),
      cardImageUrl: (json['card_image_url'] ?? '').toString(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
      updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}
