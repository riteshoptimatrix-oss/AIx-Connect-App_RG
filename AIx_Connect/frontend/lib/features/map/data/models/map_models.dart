import 'package:latlong2/latlong.dart';

import '../../../../core/config/app_config.dart';

enum MapViewMode { map, list }

enum ListGroupingMode { areaWise, plotWise }

enum UserLocationStatus {
  initial,
  loading,
  granted,
  serviceDisabled,
  denied,
  deniedForever,
  unavailable,
}

class UserLocationOutcome {
  const UserLocationOutcome({
    required this.status,
    this.position,
    this.message,
  });

  final UserLocationStatus status;
  final LatLng? position;
  final String? message;
}

class MapContact {
  const MapContact({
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
    this.distanceKm,
    this.isScannedCard = true,
    this.leadSource = '',
    this.externalLeadId = '',
    this.leadCategory = '',
    this.shareToken = '',
    this.shareUrl = '',
    this.sourceType = 'contact',
    this.ownerUserId,
    this.connectionId,
    this.username = '',
    this.businessCategories = const [],
    this.mediaCount = 0,
    this.isDiscovered = false,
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
  final double? distanceKm;
  final bool isScannedCard;
  final String leadSource;
  final String externalLeadId;
  final String leadCategory;
  final String shareToken;
  final String shareUrl;
  final String sourceType;
  final String? ownerUserId;
  final String? connectionId;
  final String username;
  final List<String> businessCategories;
  final int mediaCount;
  final bool isDiscovered;

  bool get isConnection => sourceType == 'connection';
  bool get isLeadFinder => leadSource == 'leadfinder_agent';
  bool get isEasyAdServer => leadSource == 'easyadserver';
  bool get isNetworkHighlight => isConnection || isDiscovered;

  String get sourceDisplayLabel {
    if (isConnection) return 'Connected';
    switch (leadSource) {
      case 'leadfinder_agent':
        return 'LeadFinderAgent';
      case 'easyadserver':
        return 'EasyAdServer';
      case 'scanned_card':
        return 'Scanned Card';
      case 'csv_import':
        return 'Imported';
      case 'shared_qr':
        return 'QR Lead';
      case 'manual':
        return 'Manual';
      default:
        return isScannedCard ? 'Scanned Card' : 'Manual';
    }
  }

  String get effectiveShareUrl {
    if (shareUrl.isNotEmpty) return shareUrl;
    if (shareToken.isEmpty) return '';
    return '${AppConfig.publicBaseUrl}/lead/$shareToken';
  }

  bool get hasCoordinates => latitude != null && longitude != null;

  bool get isExactLocation => locationPrecision == 'exact';

  bool get needsPrecisionUpgrade =>
      (address.isNotEmpty || area.isNotEmpty) &&
      (!hasCoordinates || !isExactLocation || mapUrl.isEmpty);

  LatLng? get latLng =>
      hasCoordinates ? LatLng(latitude!, longitude!) : null;

  String get primaryPhone =>
      phoneNumbers.isNotEmpty ? phoneNumbers.first : '';

  String get plotAndAreaLabel {
    final parts = <String>[];
    if (plotNo.isNotEmpty) parts.add(plotNo);
    if (area.isNotEmpty) parts.add(area);
    return parts.join(' • ');
  }

  MapContact copyWith({double? distanceKm}) {
    return MapContact(
      id: id,
      userId: userId,
      fullName: fullName,
      company: company,
      designation: designation,
      phoneNumbers: phoneNumbers,
      email: email,
      website: website,
      address: address,
      otherInfo: otherInfo,
      area: area,
      plotNo: plotNo,
      latitude: latitude,
      longitude: longitude,
      mapUrl: mapUrl,
      locationPrecision: locationPrecision,
      locationSource: locationSource,
      distanceKm: distanceKm ?? this.distanceKm,
      isScannedCard: isScannedCard,
      leadSource: leadSource,
      externalLeadId: externalLeadId,
      leadCategory: leadCategory,
      shareToken: shareToken,
      shareUrl: shareUrl,
      sourceType: sourceType,
      ownerUserId: ownerUserId,
      connectionId: connectionId,
      username: username,
      businessCategories: businessCategories,
      mediaCount: mediaCount,
      isDiscovered: isDiscovered,
    );
  }

  factory MapContact.fromJson(Map<String, dynamic> json) {
    final rawPhones = json['phone_numbers'];
    final phones = rawPhones is List
        ? rawPhones.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : <String>[];
    final rawCats = json['business_categories'];
    final cats = rawCats is List
        ? rawCats.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : <String>[];

    final rawLat = json['latitude'];
    final rawLng = json['longitude'];
    final rawDist = json['distance_km'];

    return MapContact(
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
      distanceKm: rawDist is num ? rawDist.toDouble() : null,
      isScannedCard: json['is_scanned_card'] as bool? ?? true,
      leadSource: (json['lead_source'] ?? '').toString(),
      externalLeadId: (json['external_lead_id'] ?? '').toString(),
      leadCategory: (json['lead_category'] ?? '').toString(),
      shareToken: (json['share_token'] ?? '').toString(),
      shareUrl: (json['share_url'] ?? '').toString(),
      sourceType: (json['source_type'] ?? 'contact').toString(),
      ownerUserId: json['owner_user_id']?.toString(),
      connectionId: json['connection_id']?.toString(),
      username: (json['username'] ?? '').toString(),
      businessCategories: cats,
      mediaCount: (json['media_count'] as num?)?.toInt() ?? 0,
      isDiscovered: json['is_discovered'] as bool? ?? false,
    );
  }
}

class MapContactsResult {
  const MapContactsResult({
    required this.items,
    required this.availableAreas,
    required this.availablePlots,
    required this.totalCount,
    required this.geocodedCount,
  });

  final List<MapContact> items;
  final List<String> availableAreas;
  final List<String> availablePlots;
  final int totalCount;
  final int geocodedCount;

  factory MapContactsResult.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map<String, dynamic>>()
            .map(MapContact.fromJson)
            .toList()
        : <MapContact>[];

    final rawAreas = json['available_areas'];
    final areas = rawAreas is List
        ? rawAreas.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : <String>[];

    final rawPlots = json['available_plots'];
    final plots = rawPlots is List
        ? rawPlots.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : <String>[];

    return MapContactsResult(
      items: items,
      availableAreas: areas,
      availablePlots: plots,
      totalCount: (json['total_count'] as num?)?.toInt() ?? items.length,
      geocodedCount: (json['geocoded_count'] as num?)?.toInt() ??
          items.where((c) => c.hasCoordinates).length,
    );
  }
}

class AskNetworkDirectoryItem {
  const AskNetworkDirectoryItem({
    required this.id,
    required this.sourceType,
    this.userId,
    this.connectionId,
    required this.contactName,
    this.businessName = '',
    this.businessCategories = const [],
    this.profession = '',
    this.mobileNumber = '',
    this.additionalMobileNumbers = const [],
    this.businessAddress = '',
    this.location = '',
    this.website = '',
    this.email = '',
    this.googleMapsLink = '',
    this.username = '',
    this.groupLabel = '',
    this.matchReasons = const [],
    this.score = 0,
    this.latitude,
    this.longitude,
    this.hasCoordinates = false,
    this.area = '',
    this.plotNo = '',
    this.mediaCount = 0,
  });

  final String id;
  final String sourceType;
  final String? userId;
  final String? connectionId;
  final String contactName;
  final String businessName;
  final List<String> businessCategories;
  final String profession;
  final String mobileNumber;
  final List<String> additionalMobileNumbers;
  final String businessAddress;
  final String location;
  final String website;
  final String email;
  final String googleMapsLink;
  final String username;
  final String groupLabel;
  final List<String> matchReasons;
  final int score;
  final double? latitude;
  final double? longitude;
  final bool hasCoordinates;
  final String area;
  final String plotNo;
  final int mediaCount;

  bool get isConnection => sourceType == 'connection';

  String get displayAddress =>
      businessAddress.isNotEmpty ? businessAddress : location;

  MapContact toMapContact() {
    final phones = <String>[
      if (mobileNumber.isNotEmpty) mobileNumber,
      ...additionalMobileNumbers,
    ];
    return MapContact(
      id: isConnection ? 'conn-$id' : id,
      userId: userId ?? id,
      fullName: contactName,
      company: businessName,
      designation: businessCategories.isNotEmpty
          ? businessCategories.join(' • ')
          : profession,
      phoneNumbers: phones,
      email: email,
      website: website,
      address: displayAddress,
      otherInfo: groupLabel,
      area: area,
      plotNo: plotNo,
      latitude: latitude,
      longitude: longitude,
      mapUrl: googleMapsLink,
      sourceType: sourceType,
      ownerUserId: userId,
      connectionId: connectionId,
      username: username,
      businessCategories: businessCategories,
      mediaCount: mediaCount,
      isDiscovered: true,
    );
  }

  factory AskNetworkDirectoryItem.fromJson(Map<String, dynamic> json) {
    final rawCats = json['business_categories'];
    final rawExtra = json['additional_mobile_numbers'];
    final rawReasons = json['match_reasons'];
    final rawLat = json['latitude'];
    final rawLng = json['longitude'];
    return AskNetworkDirectoryItem(
      id: (json['id'] ?? '').toString(),
      sourceType: (json['source_type'] ?? 'contact').toString(),
      userId: json['user_id']?.toString(),
      connectionId: json['connection_id']?.toString(),
      contactName: (json['contact_name'] ?? json['name'] ?? '').toString(),
      businessName: (json['business_name'] ?? '').toString(),
      businessCategories: rawCats is List
          ? rawCats.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
      profession: (json['profession'] ?? '').toString(),
      mobileNumber: (json['mobile_number'] ?? '').toString(),
      additionalMobileNumbers: rawExtra is List
          ? rawExtra.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
      businessAddress: (json['business_address'] ?? '').toString(),
      location: (json['location'] ?? '').toString(),
      website: (json['website'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      googleMapsLink: (json['google_maps_link'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      groupLabel: (json['group_label'] ?? '').toString(),
      matchReasons: rawReasons is List
          ? rawReasons
              .map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toList()
          : const [],
      score: (json['score'] as num?)?.toInt() ?? 0,
      latitude: rawLat is num ? rawLat.toDouble() : null,
      longitude: rawLng is num ? rawLng.toDouble() : null,
      hasCoordinates: json['has_coordinates'] as bool? ??
          (rawLat is num && rawLng is num),
      area: (json['area'] ?? '').toString(),
      plotNo: (json['plot_no'] ?? '').toString(),
      mediaCount: (json['media_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class AskNetworkDirectoryResponse {
  const AskNetworkDirectoryResponse({
    required this.query,
    this.interpretedLocation,
    this.interpretedKeywords = const [],
    this.totalCount = 0,
    this.items = const [],
  });

  final String query;
  final String? interpretedLocation;
  final List<String> interpretedKeywords;
  final int totalCount;
  final List<AskNetworkDirectoryItem> items;

  factory AskNetworkDirectoryResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map<String, dynamic>>()
            .map(AskNetworkDirectoryItem.fromJson)
            .toList()
        : <AskNetworkDirectoryItem>[];
    final rawKw = json['interpreted_keywords'];
    return AskNetworkDirectoryResponse(
      query: (json['query'] ?? '').toString(),
      interpretedLocation: json['interpreted_location']?.toString(),
      interpretedKeywords: rawKw is List
          ? rawKw.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
      totalCount: (json['total_count'] as num?)?.toInt() ?? items.length,
      items: items,
    );
  }
}
