class BusinessCategoryModel {
  const BusinessCategoryModel({
    required this.slug,
    required this.name,
    this.keywords = const [],
  });

  final String slug;
  final String name;
  final List<String> keywords;

  static const List<BusinessCategoryModel> defaultCategories = [
    BusinessCategoryModel(slug: 'real_estate', name: 'Real Estate'),
    BusinessCategoryModel(slug: 'construction', name: 'Construction'),
    BusinessCategoryModel(slug: 'interior_design', name: 'Interior Design'),
    BusinessCategoryModel(slug: 'architecture', name: 'Architecture'),
    BusinessCategoryModel(slug: 'manufacturing', name: 'Manufacturing'),
    BusinessCategoryModel(
      slug: 'wholesale_distribution',
      name: 'Wholesale & Distribution',
    ),
    BusinessCategoryModel(slug: 'retail', name: 'Retail'),
    BusinessCategoryModel(slug: 'it_software', name: 'IT & Software'),
    BusinessCategoryModel(
      slug: 'marketing_advertising',
      name: 'Marketing & Advertising',
    ),
    BusinessCategoryModel(
      slug: 'finance_accounting',
      name: 'Finance & Accounting',
    ),
    BusinessCategoryModel(slug: 'legal_services', name: 'Legal Services'),
    BusinessCategoryModel(slug: 'healthcare', name: 'Healthcare'),
    BusinessCategoryModel(slug: 'education', name: 'Education'),
    BusinessCategoryModel(
      slug: 'logistics_transportation',
      name: 'Logistics & Transportation',
    ),
    BusinessCategoryModel(slug: 'hospitality', name: 'Hospitality'),
    BusinessCategoryModel(
      slug: 'professional_services',
      name: 'Professional Services',
    ),
    BusinessCategoryModel(slug: 'other', name: 'Other'),
  ];

  factory BusinessCategoryModel.fromJson(Map<String, dynamic> json) {
    final rawKeywords = json['keywords'];
    return BusinessCategoryModel(
      slug: (json['slug'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      keywords: rawKeywords is List
          ? rawKeywords.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
    );
  }
}

class BusinessProfileModel {
  const BusinessProfileModel({
    required this.fullName,
    required this.businessName,
    required this.mobileNumber,
    this.additionalMobileNumbers = const [],
    required this.businessAddress,
    this.website = '',
    this.emailAddress = '',
    required this.googleMapsLink,
    required this.businessCategories,
    this.updatedAt,
  });

  final String fullName;
  final String businessName;
  final String mobileNumber;
  final List<String> additionalMobileNumbers;
  final String businessAddress;
  final String website;
  final String emailAddress;
  final String googleMapsLink;
  final List<String> businessCategories;
  final DateTime? updatedAt;

  factory BusinessProfileModel.fromJson(Map<String, dynamic> json) {
    final rawExtra = json['additional_mobile_numbers'];
    final rawCats = json['business_categories'];
    final rawUpdated = json['updated_at'];
    return BusinessProfileModel(
      fullName: (json['full_name'] ?? '').toString(),
      businessName: (json['business_name'] ?? '').toString(),
      mobileNumber: (json['mobile_number'] ?? '').toString(),
      additionalMobileNumbers: rawExtra is List
          ? rawExtra.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
      businessAddress: (json['business_address'] ?? '').toString(),
      website: (json['website'] ?? '').toString(),
      emailAddress: (json['email_address'] ?? '').toString(),
      googleMapsLink: (json['google_maps_link'] ?? '').toString(),
      businessCategories: rawCats is List
          ? rawCats.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
      updatedAt: rawUpdated is String ? DateTime.tryParse(rawUpdated) : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'full_name': fullName,
      'business_name': businessName,
      'mobile_number': mobileNumber,
      'additional_mobile_numbers': additionalMobileNumbers,
      'business_address': businessAddress,
      'website': website,
      'email_address': emailAddress,
      'google_maps_link': googleMapsLink,
      'business_categories': businessCategories,
      if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
    };
  }
}

class UserModel {
  const UserModel({
    required this.id,
    required this.fullName,
    required this.email,
    this.username = '',
    this.headline = '',
    this.company = '',
    this.avatarUrl = '',
    this.role = 'user',
    this.userType,
    this.businessProfileCompleted = false,
    this.businessProfile,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String fullName;
  final String email;
  final String username;
  final String headline;
  final String company;
  final String avatarUrl;
  final String role;
  final String? userType;
  final bool businessProfileCompleted;
  final BusinessProfileModel? businessProfile;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isAdmin => role == 'admin';

  bool get needsUserTypeSelection =>
      userType == null || userType!.trim().isEmpty;

  bool get isExplorer => userType == 'explorer';

  bool get isBusinessOwner => userType == 'business_owner';

  bool get canUseAskMyNetwork =>
      isBusinessOwner && businessProfileCompleted && businessProfile != null;

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final rawType = json['user_type'];
    final normalizedType = rawType is String && rawType.trim().isNotEmpty
        ? rawType.trim().toLowerCase()
        : null;
    final rawBp = json['business_profile'];
    final bp = rawBp is Map<String, dynamic>
        ? BusinessProfileModel.fromJson(rawBp)
        : null;
    final completed =
        (json['business_profile_completed'] as bool? ?? false) && bp != null;

    return UserModel(
      id: json['id'] as String,
      fullName: json['full_name'] as String,
      email: json['email'] as String,
      username: (json['username'] ?? '').toString(),
      headline: (json['headline'] ?? '').toString(),
      company: (json['company'] ?? '').toString(),
      avatarUrl: (json['avatar_url'] ?? '').toString(),
      role: (json['role'] ?? 'user').toString().toLowerCase(),
      userType: normalizedType,
      businessProfileCompleted: completed,
      businessProfile: bp,
      isActive: json['is_active'] as bool? ?? true,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'full_name': fullName,
      'email': email,
      'username': username,
      'headline': headline,
      'company': company,
      'avatar_url': avatarUrl,
      'role': role,
      'user_type': userType,
      'business_profile_completed': businessProfileCompleted,
      'business_profile': businessProfile?.toJson(),
      'is_active': isActive,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}
