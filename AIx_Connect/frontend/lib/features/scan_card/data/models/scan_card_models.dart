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
    this.isScannedCard = true,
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
  final bool isScannedCard;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory SavedScannedContact.fromJson(Map<String, dynamic> json) {
    final rawPhones = json['phone_numbers'];
    final phones = rawPhones is List
        ? rawPhones.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : <String>[];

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
      isScannedCard: json['is_scanned_card'] as bool? ?? true,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
      updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}
