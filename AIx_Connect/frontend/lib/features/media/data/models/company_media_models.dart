import '../../../../core/config/app_config.dart';

class CompanyMediaItemModel {
  const CompanyMediaItemModel({
    required this.id,
    required this.ownerUserId,
    this.contactId,
    required this.title,
    this.description = '',
    required this.mediaType,
    required this.filename,
    required this.contentType,
    required this.fileSize,
    this.visibility = 'network',
    required this.downloadPath,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String ownerUserId;
  final String? contactId;
  final String title;
  final String description;
  final String mediaType; // document, image, video, other
  final String filename;
  final String contentType;
  final int fileSize;
  final String visibility; // network, private
  final String downloadPath;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isImage => mediaType == 'image';
  bool get isVideo => mediaType == 'video';
  bool get isDocument => mediaType == 'document';
  bool get isSharedWithNetwork => visibility == 'network';

  String get formattedSize {
    if (fileSize < 1024) return '$fileSize B';
    if (fileSize < 1024 * 1024) {
      return '${(fileSize / 1024).toStringAsFixed(1)} KB';
    }
    return '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String buildAuthenticatedUrl(String? accessToken) {
    final base = AppConfig.apiBaseUrl;
    final cleanPath =
        downloadPath.startsWith('/') ? downloadPath : '/$downloadPath';
    if (accessToken == null || accessToken.isEmpty) {
      return '$base$cleanPath';
    }
    return '$base$cleanPath?token=${Uri.encodeComponent(accessToken)}';
  }

  factory CompanyMediaItemModel.fromJson(Map<String, dynamic> json) {
    return CompanyMediaItemModel(
      id: (json['id'] ?? '').toString(),
      ownerUserId: (json['owner_user_id'] ?? '').toString(),
      contactId: json['contact_id']?.toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      mediaType: (json['media_type'] ?? 'other').toString(),
      filename: (json['filename'] ?? 'file').toString(),
      contentType:
          (json['content_type'] ?? 'application/octet-stream').toString(),
      fileSize: (json['file_size'] as num?)?.toInt() ?? 0,
      visibility: (json['visibility'] ?? 'network').toString(),
      downloadPath: (json['download_path'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}

class CompanyProfileSummaryModel {
  const CompanyProfileSummaryModel({
    required this.ownerUserId,
    this.contactId,
    this.sourceType = 'connection',
    required this.contactName,
    this.businessName = '',
    this.username = '',
    this.headline = '',
    this.businessCategories = const [],
    this.mobileNumber = '',
    this.additionalMobileNumbers = const [],
    this.businessAddress = '',
    this.area = '',
    this.plotNo = '',
    this.website = '',
    this.email = '',
    this.googleMapsLink = '',
  });

  final String ownerUserId;
  final String? contactId;
  final String sourceType;
  final String contactName;
  final String businessName;
  final String username;
  final String headline;
  final List<String> businessCategories;
  final String mobileNumber;
  final List<String> additionalMobileNumbers;
  final String businessAddress;
  final String area;
  final String plotNo;
  final String website;
  final String email;
  final String googleMapsLink;

  factory CompanyProfileSummaryModel.fromJson(Map<String, dynamic> json) {
    final rawCats = json['business_categories'];
    final rawExtra = json['additional_mobile_numbers'];
    return CompanyProfileSummaryModel(
      ownerUserId: (json['owner_user_id'] ?? '').toString(),
      contactId: json['contact_id']?.toString(),
      sourceType: (json['source_type'] ?? 'connection').toString(),
      contactName: (json['contact_name'] ?? '').toString(),
      businessName: (json['business_name'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      headline: (json['headline'] ?? '').toString(),
      businessCategories: rawCats is List
          ? rawCats.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
      mobileNumber: (json['mobile_number'] ?? '').toString(),
      additionalMobileNumbers: rawExtra is List
          ? rawExtra.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
      businessAddress: (json['business_address'] ?? '').toString(),
      area: (json['area'] ?? '').toString(),
      plotNo: (json['plot_no'] ?? '').toString(),
      website: (json['website'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      googleMapsLink: (json['google_maps_link'] ?? '').toString(),
    );
  }
}

class CompanyMediaListResult {
  const CompanyMediaListResult({
    required this.items,
    required this.totalCount,
    this.countsByType = const {},
  });

  final List<CompanyMediaItemModel> items;
  final int totalCount;
  final Map<String, int> countsByType;

  factory CompanyMediaListResult.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final rawCounts = json['counts_by_type'];
    return CompanyMediaListResult(
      items: rawItems is List
          ? rawItems
              .whereType<Map<String, dynamic>>()
              .map(CompanyMediaItemModel.fromJson)
              .toList()
          : const [],
      totalCount: (json['total_count'] as num?)?.toInt() ?? 0,
      countsByType: rawCounts is Map
          ? rawCounts.map(
              (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
            )
          : const {},
    );
  }
}

class PersonCompanyMediaExplorerResult {
  const PersonCompanyMediaExplorerResult({
    this.profile,
    required this.items,
    required this.totalCount,
    this.countsByType = const {},
  });

  final CompanyProfileSummaryModel? profile;
  final List<CompanyMediaItemModel> items;
  final int totalCount;
  final Map<String, int> countsByType;

  factory PersonCompanyMediaExplorerResult.fromJson(
    Map<String, dynamic> json,
  ) {
    final rawProfile = json['profile'];
    final rawItems = json['items'];
    final rawCounts = json['counts_by_type'];
    return PersonCompanyMediaExplorerResult(
      profile: rawProfile is Map<String, dynamic>
          ? CompanyProfileSummaryModel.fromJson(rawProfile)
          : null,
      items: rawItems is List
          ? rawItems
              .whereType<Map<String, dynamic>>()
              .map(CompanyMediaItemModel.fromJson)
              .toList()
          : const [],
      totalCount: (json['total_count'] as num?)?.toInt() ?? 0,
      countsByType: rawCounts is Map
          ? rawCounts.map(
              (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
            )
          : const {},
    );
  }
}
