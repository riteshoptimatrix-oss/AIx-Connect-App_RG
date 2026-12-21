import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/network/api_exception.dart';
import '../../../scan_card/data/models/scan_card_models.dart';
import '../../data/models/map_models.dart';
import '../../data/repositories/map_repository.dart';

typedef UserLocationFetcher = Future<UserLocationOutcome> Function();

class MapProvider extends ChangeNotifier {
  MapProvider({
    required this.repository,
    UserLocationFetcher? locationFetcher,
  }) : _locationFetcher = locationFetcher ?? _defaultLocationFetcher;

  static const double defaultRadiusKm = 7.0;
  static const double earthMeanRadiusKm = 6371.0088;
  static const LatLng fallbackMapCenter = LatLng(23.0225, 72.5714);

  final MapRepository repository;
  final UserLocationFetcher _locationFetcher;

  List<MapContact> _allContacts = const [];
  List<String> _availableAreas = const [];
  List<String> _availablePlots = const [];

  bool _isLoading = false;
  bool _isEnriching = false;
  bool _hasLoaded = false;
  bool _sessionExpired = false;
  String? _errorMessage;
  String? _locatingContactId;

  UserLocationStatus _locationStatus = UserLocationStatus.initial;
  LatLng? _userPosition;
  bool _isManualLocation = false;
  String? _locationMessage;

  String? _selectedArea;
  String? _selectedPlot;
  String _searchQuery = '';
  bool _filterWithinRadius = false;
  bool _filterNetworkOnly = false;

  MapViewMode _viewMode = MapViewMode.map;
  ListGroupingMode _listGroupingMode = ListGroupingMode.areaWise;
  MapContact? _selectedContact;
  MapContact? _sharedLeadContact;
  List<MapContact> _askOverlayContacts = const [];
  bool _isResolvingSharedLead = false;
  bool _isSavingSharedLead = false;

  bool _isAskingNetwork = false;
  bool _hasAskedNetwork = false;
  String _askNetworkQuery = '';
  String? _askNetworkError;
  AskNetworkDirectoryResponse? _askNetworkResponse;

  bool get isLoading => _isLoading;
  bool get isEnriching => _isEnriching;
  bool get hasLoaded => _hasLoaded;
  bool get sessionExpired => _sessionExpired;
  String? get errorMessage => _errorMessage;
  String? get locatingContactId => _locatingContactId;

  UserLocationStatus get locationStatus => _locationStatus;
  LatLng? get userPosition => _userPosition;
  bool get isManualLocation => _isManualLocation;
  String? get locationMessage => _locationMessage;

  String? get selectedArea => _selectedArea;
  String? get selectedPlot => _selectedPlot;
  String get searchQuery => _searchQuery;
  bool get filterWithinRadius => _filterWithinRadius;
  bool get filterNetworkOnly => _filterNetworkOnly;
  bool get hasAskOverlay => _askOverlayContacts.isNotEmpty;
  int get askOverlayCount => _askOverlayContacts.length;
  int get networkHighlightCount =>
      _allContacts.where((c) => c.isNetworkHighlight).length;

  MapViewMode get viewMode => _viewMode;
  ListGroupingMode get listGroupingMode => _listGroupingMode;
  MapContact? get selectedContact => _selectedContact;
  MapContact? get sharedLeadContact => _sharedLeadContact;
  bool get isResolvingSharedLead => _isResolvingSharedLead;
  bool get isSavingSharedLead => _isSavingSharedLead;

  bool get isAskingNetwork => _isAskingNetwork;
  bool get hasAskedNetwork => _hasAskedNetwork;
  String get askNetworkQuery => _askNetworkQuery;
  String? get askNetworkError => _askNetworkError;
  AskNetworkDirectoryResponse? get askNetworkResponse => _askNetworkResponse;
  List<AskNetworkDirectoryItem> get askNetworkResults =>
      _askNetworkResponse?.items ?? const [];

  bool isSharedLeadNotSaved(MapContact contact) {
    if (_sharedLeadContact == null || _sharedLeadContact!.id != contact.id) {
      return false;
    }
    return !_allContacts.any((c) => c.id == contact.id);
  }

  List<String> get availableAreas => _availableAreas;

  List<String> get availablePlots {
    if (_selectedArea == null || _selectedArea!.isEmpty) {
      return _availablePlots;
    }
    final areaLower = _selectedArea!.toLowerCase();
    final set = <String>{};
    for (final c in _allContacts) {
      if (c.area.toLowerCase() == areaLower && c.plotNo.isNotEmpty) {
        set.add(c.plotNo);
      }
    }
    final sorted = set.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return sorted;
  }

  List<MapContact> get filteredContacts {
    if (_askOverlayContacts.isNotEmpty) {
      return _askOverlayContacts;
    }
    final areaLower = _selectedArea?.trim().toLowerCase() ?? '';
    final plotLower = _selectedPlot?.trim().toLowerCase() ?? '';
    final qLower = _searchQuery.trim().toLowerCase();

    final result = _allContacts.where((c) {
      if (_filterNetworkOnly && !c.isNetworkHighlight) {
        return false;
      }
      if (areaLower.isNotEmpty &&
          !c.area.toLowerCase().contains(areaLower) &&
          !c.address.toLowerCase().contains(areaLower)) {
        return false;
      }
      if (plotLower.isNotEmpty &&
          !c.plotNo.toLowerCase().contains(plotLower) &&
          !c.address.toLowerCase().contains(plotLower)) {
        return false;
      }
      if (qLower.isNotEmpty) {
        final haystack = [
          c.fullName,
          c.company,
          c.designation,
          c.businessCategories.join(' '),
          c.address,
          c.area,
          c.plotNo,
          c.email,
          c.phoneNumbers.join(' '),
        ].join(' ').toLowerCase();
        if (!haystack.contains(qLower)) {
          return false;
        }
      }
      return true;
    }).toList();

    if (_userPosition != null) {
      result.sort((a, b) {
        final da = distanceKmFor(a);
        final db = distanceKmFor(b);
        if (da == null && db == null) return 0;
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      });
    }
    return result;
  }

  /// Contacts positioned on the map. By default displays all existing geocoded
  /// contacts so none are hidden; when [filterWithinRadius] is enabled,
  /// filters to only pins inside the 7 km circle.
  List<MapContact> get mapPinContacts {
    final base = filteredContacts.where((c) {
      if (!c.hasCoordinates) return false;
      if (_filterWithinRadius && _userPosition != null) {
        return isWithinRadius(c);
      }
      return true;
    }).toList();

    final shared = _sharedLeadContact;
    if (shared != null &&
        shared.hasCoordinates &&
        !base.any((c) => c.id == shared.id)) {
      base.insert(0, shared);
    }
    return base;
  }

  int get withinRadiusCount {
    if (_userPosition == null) return 0;
    return filteredContacts.where((c) => c.hasCoordinates && isWithinRadius(c)).length;
  }

  bool isWithinRadius(MapContact contact) {
    final dist = distanceKmFor(contact);
    return dist != null && dist <= defaultRadiusKm;
  }

  /// Contacts displayed in List view (always includes contacts without
  /// coordinates so nothing is lost).
  List<MapContact> get listContacts => filteredContacts;

  int get unresolvedCount =>
      filteredContacts.where((c) => !c.hasCoordinates).length;

  int get impreciseCount =>
      filteredContacts.where((c) => c.needsPrecisionUpgrade).length;

  /// Exact spherical Haversine distance in kilometers using Earth mean radius.
  static double haversineKm(LatLng from, LatLng to) {
    final lat1 = from.latitude * math.pi / 180.0;
    final lat2 = to.latitude * math.pi / 180.0;
    final dLat = (to.latitude - from.latitude) * math.pi / 180.0;
    final dLon = (to.longitude - from.longitude) * math.pi / 180.0;

    final sinLat = math.sin(dLat / 2);
    final sinLon = math.sin(dLon / 2);
    final a = sinLat * sinLat +
        math.cos(lat1) * math.cos(lat2) * sinLon * sinLon;
    final c = 2 * math.asin(math.min(1.0, math.sqrt(a)));
    return earthMeanRadiusKm * c;
  }

  /// Generates an exact geodesic circle polygon (in km) around [center]
  /// so the rendered circle matches [haversineKm] accurately at all bearings.
  static List<LatLng> buildGeodesicCircle(
    LatLng center, {
    double radiusKm = defaultRadiusKm,
    int steps = 72,
  }) {
    final angularDist = radiusKm / earthMeanRadiusKm;
    final lat1 = center.latitude * math.pi / 180.0;
    final lon1 = center.longitude * math.pi / 180.0;
    final points = <LatLng>[];

    for (int i = 0; i < steps; i++) {
      final bearing = (2 * math.pi * i) / steps;
      final lat2 = math.asin(
        math.sin(lat1) * math.cos(angularDist) +
            math.cos(lat1) * math.sin(angularDist) * math.cos(bearing),
      );
      final lon2 = lon1 +
          math.atan2(
            math.sin(bearing) * math.sin(angularDist) * math.cos(lat1),
            math.cos(angularDist) - math.sin(lat1) * math.sin(lat2),
          );
      points.add(LatLng(lat2 * 180.0 / math.pi, lon2 * 180.0 / math.pi));
    }
    return points;
  }

  double? distanceKmFor(MapContact contact) {
    final pos = _userPosition;
    final target = contact.latLng;
    if (pos == null || target == null) return contact.distanceKm;
    final km = haversineKm(pos, target);
    return double.parse(km.toStringAsFixed(2));
  }

  LatLng get initialMapCenter {
    if (_userPosition != null) return _userPosition!;
    final pins = mapPinContacts;
    if (pins.isNotEmpty && pins.first.latLng != null) {
      return pins.first.latLng!;
    }
    return fallbackMapCenter;
  }

  Future<void> initialize({String? initialAreaFilter}) async {
    if (initialAreaFilter != null && initialAreaFilter.trim().isNotEmpty) {
      _selectedArea = initialAreaFilter.trim();
      _selectedPlot = null;
    }
    await Future.wait([
      detectUserLocation(),
      loadMapContacts(force: !_hasLoaded),
    ]);
  }

  Future<void> detectUserLocation() async {
    _locationStatus = UserLocationStatus.loading;
    _locationMessage = null;
    _isManualLocation = false;
    notifyListeners();

    final outcome = await _locationFetcher();
    _locationStatus = outcome.status;
    _userPosition = outcome.position;
    _locationMessage = outcome.message;
    notifyListeners();
  }

  void setManualUserLocation(LatLng position) {
    _userPosition = position;
    _isManualLocation = true;
    _locationStatus = UserLocationStatus.granted;
    _locationMessage = null;
    notifyListeners();
  }

  Future<void> loadMapContacts({bool force = false}) async {
    if (_isLoading) return;
    if (_hasLoaded && !force) return;

    _isLoading = true;
    _errorMessage = null;
    _sessionExpired = false;
    notifyListeners();

    try {
      final result = await repository.fetchMapContacts(
        userLat: _userPosition?.latitude,
        userLng: _userPosition?.longitude,
      );
      _allContacts = result.items;
      _availableAreas = result.availableAreas;
      _availablePlots = result.availablePlots;
      _hasLoaded = true;

      if (_selectedContact != null) {
        final updated = _allContacts.where((c) => c.id == _selectedContact!.id);
        _selectedContact = updated.isNotEmpty ? updated.first : null;
      }
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        _sessionExpired = true;
      }
      _errorMessage = e.message;
    } catch (_) {
      _errorMessage = 'Unable to load map contacts right now.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<int> enrichMissingLocations({bool runPlaywright = false}) async {
    if (_isEnriching) return 0;
    _isEnriching = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final count = await repository.enrichMissingLocations(
        runPlaywright: runPlaywright,
      );
      await loadMapContacts(force: true);
      return count;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      return 0;
    } catch (_) {
      _errorMessage = 'Could not resolve missing locations.';
      return 0;
    } finally {
      _isEnriching = false;
      notifyListeners();
    }
  }

  Future<bool> locateSingleContact(
    String contactId, {
    bool runPlaywright = true,
  }) async {
    _locatingContactId = contactId;
    notifyListeners();
    try {
      final updated = await repository.locateContact(
        contactId,
        runPlaywright: runPlaywright,
      );
      _allContacts = _allContacts
          .map((c) => c.id == updated.id ? updated : c)
          .toList();
      if (_selectedContact?.id == updated.id) {
        _selectedContact = updated;
      }
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _errorMessage = 'Unable to locate contact.';
      notifyListeners();
      return false;
    } finally {
      _locatingContactId = null;
      notifyListeners();
    }
  }

  static String? extractShareTokenFromQr(String rawValue) {
    final trimmed = rawValue.trim();
    if (trimmed.isEmpty) return null;

    final uri = Uri.tryParse(trimmed);
    if (uri != null && (uri.hasScheme || trimmed.contains('/lead/'))) {
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      final leadIdx = segments.indexOf('lead');
      if (leadIdx != -1 && leadIdx + 1 < segments.length) {
        return segments[leadIdx + 1].trim();
      }
      if (uri.scheme == 'aixconnect' &&
          uri.host == 'lead' &&
          segments.isNotEmpty) {
        return segments.first.trim();
      }
    }

    if (RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(trimmed)) {
      return trimmed;
    }
    return null;
  }

  Future<bool> openSharedLeadByToken(String shareToken) async {
    final token = shareToken.trim();
    if (token.isEmpty) return false;

    _errorMessage = null;
    _viewMode = MapViewMode.map;

    final localMatches = _allContacts.where((c) => c.shareToken == token);
    if (localMatches.isNotEmpty) {
      final match = localMatches.first;
      _sharedLeadContact = null;
      _selectedArea = null;
      _selectedPlot = null;
      _searchQuery = '';
      _filterWithinRadius = false;
      _selectedContact = match;
      notifyListeners();
      return true;
    }

    _isResolvingSharedLead = true;
    notifyListeners();
    try {
      final lead = await repository.fetchSharedLead(token);
      _selectedArea = null;
      _selectedPlot = null;
      _searchQuery = '';
      _filterWithinRadius = false;
      _sharedLeadContact = lead;
      _selectedContact = lead;
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Could not load lead from QR code.';
      return false;
    } finally {
      _isResolvingSharedLead = false;
      notifyListeners();
    }
  }

  Future<SavedScannedContact?> saveActiveSharedLead() async {
    final shared = _sharedLeadContact;
    if (shared == null || shared.shareToken.isEmpty || _isSavingSharedLead) {
      return null;
    }
    _isSavingSharedLead = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final saved = await repository.saveSharedLead(shared.shareToken);
      _sharedLeadContact = null;
      await loadMapContacts(force: true);
      final savedMatch = _allContacts.where((c) => c.id == saved.id);
      if (savedMatch.isNotEmpty) {
        _selectedContact = savedMatch.first;
      }
      return saved;
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _errorMessage = e.message;
      return null;
    } catch (_) {
      _errorMessage = 'Unable to save shared lead right now.';
      return null;
    } finally {
      _isSavingSharedLead = false;
      notifyListeners();
    }
  }

  void applyAreaFilter(String? area) {
    final normalized = area?.trim();
    if (_selectedArea == normalized) {
      _selectedArea = null;
    } else {
      _selectedArea = (normalized == null || normalized.isEmpty) ? null : normalized;
    }
    _selectedPlot = null;
    _selectedContact = null;
    notifyListeners();
  }

  void setAreaFilterExplicit(String? area) {
    final normalized = area?.trim();
    _selectedArea = (normalized == null || normalized.isEmpty) ? null : normalized;
    _selectedPlot = null;
    _selectedContact = null;
    notifyListeners();
  }

  void applyPlotFilter(String? plotNo) {
    final normalized = plotNo?.trim();
    if (_selectedPlot == normalized) {
      _selectedPlot = null;
    } else {
      _selectedPlot = (normalized == null || normalized.isEmpty) ? null : normalized;
    }
    _selectedContact = null;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setFilterWithinRadius(bool value) {
    _filterWithinRadius = value;
    _selectedContact = null;
    notifyListeners();
  }

  void setViewMode(MapViewMode mode) {
    if (_viewMode == mode) return;
    _viewMode = mode;
    notifyListeners();
  }

  void setListGroupingMode(ListGroupingMode mode) {
    if (_listGroupingMode == mode) return;
    _listGroupingMode = mode;
    notifyListeners();
  }

  void selectContact(MapContact? contact) {
    _selectedContact = contact;
    notifyListeners();
  }

  void clearFilters() {
    _selectedArea = null;
    _selectedPlot = null;
    _searchQuery = '';
    _filterWithinRadius = false;
    _filterNetworkOnly = false;
    _askOverlayContacts = const [];
    _selectedContact = null;
    notifyListeners();
  }

  void setFilterNetworkOnly(bool value) {
    _filterNetworkOnly = value;
    _askOverlayContacts = const [];
    _selectedContact = null;
    notifyListeners();
  }

  void showAskResultsOnMap(
    List<AskNetworkDirectoryItem> items, {
    AskNetworkDirectoryItem? focusItem,
  }) {
    final mapped = items.map((e) => e.toMapContact()).toList();
    _askOverlayContacts = mapped;
    _hasAskedNetwork = false;
    _viewMode = MapViewMode.map;
    if (focusItem != null) {
      final focusContact = focusItem.toMapContact();
      final idx = mapped.indexWhere((c) => c.id == focusContact.id);
      _selectedContact = idx >= 0 ? mapped[idx] : focusContact;
    } else if (mapped.isNotEmpty) {
      final firstWithPin = mapped.where((c) => c.hasCoordinates).toList();
      _selectedContact =
          firstWithPin.isNotEmpty ? firstWithPin.first : mapped.first;
    }
    notifyListeners();
  }

  void clearAskOverlay() {
    if (_askOverlayContacts.isEmpty) return;
    _askOverlayContacts = const [];
    _selectedContact = null;
    notifyListeners();
  }

  Future<void> searchAskNetwork(String rawQuery) async {
    final cleaned = rawQuery.trim();
    if (cleaned.isEmpty) {
      clearAskNetwork();
      return;
    }

    _askNetworkQuery = cleaned;
    _hasAskedNetwork = true;
    _isAskingNetwork = true;
    _askNetworkError = null;
    notifyListeners();

    try {
      _askNetworkResponse = await repository.askMyNetwork(query: cleaned);
      // Reload map contacts in background so discovered entries persist on Map too
      loadMapContacts(force: true);
    } on ApiException catch (e) {
      if (e.isUnauthorized) _sessionExpired = true;
      _askNetworkError = e.message;
      _askNetworkResponse = null;
    } catch (_) {
      _askNetworkError = 'Unable to search your network right now.';
      _askNetworkResponse = null;
    } finally {
      _isAskingNetwork = false;
      notifyListeners();
    }
  }

  void clearAskNetwork() {
    _askNetworkQuery = '';
    _hasAskedNetwork = false;
    _isAskingNetwork = false;
    _askNetworkError = null;
    _askNetworkResponse = null;
    notifyListeners();
  }

  static Future<UserLocationOutcome> _defaultLocationFetcher() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return const UserLocationOutcome(
          status: UserLocationStatus.serviceDisabled,
          message: 'Location services are turned off. Showing all saved map pins.',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return const UserLocationOutcome(
            status: UserLocationStatus.denied,
            message: 'Location permission denied. Grant permission to filter within 7 km.',
          );
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return const UserLocationOutcome(
          status: UserLocationStatus.deniedForever,
          message:
              'Location permission is permanently denied. Enable it in Settings to see the 7 km radius.',
        );
      }

      final LocationSettings settings = kIsWeb
          ? WebSettings(
              accuracy: LocationAccuracy.best,
              maximumAge: Duration.zero,
              timeLimit: const Duration(seconds: 15),
            )
          : const LocationSettings(
              accuracy: LocationAccuracy.best,
              timeLimit: Duration(seconds: 15),
            );

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: settings,
      );
      return UserLocationOutcome(
        status: UserLocationStatus.granted,
        position: LatLng(pos.latitude, pos.longitude),
      );
    } catch (_) {
      return const UserLocationOutcome(
        status: UserLocationStatus.unavailable,
        message: 'Could not determine GPS position. Long-press map to set your location.',
      );
    }
  }

  void reset() {
    _allContacts = const [];
    _availableAreas = const [];
    _availablePlots = const [];
    _isLoading = false;
    _isEnriching = false;
    _hasLoaded = false;
    _sessionExpired = false;
    _errorMessage = null;
    _locatingContactId = null;
    _selectedArea = null;
    _selectedPlot = null;
    _searchQuery = '';
    _filterWithinRadius = false;
    _filterNetworkOnly = false;
    _selectedContact = null;
    _sharedLeadContact = null;
    _askOverlayContacts = const [];
    _askNetworkResponse = null;
    _hasAskedNetwork = false;
    _askNetworkQuery = '';
    notifyListeners();
  }
}
