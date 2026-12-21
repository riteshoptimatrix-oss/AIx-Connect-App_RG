import 'package:flutter/foundation.dart';

import '../../data/models/dashboard_models.dart';
import '../../data/repositories/dashboard_repository.dart';

class DashboardProvider extends ChangeNotifier {
  DashboardProvider({required this.repository});

  final DashboardRepository repository;

  bool _isLoading = false;
  bool _hasLoaded = false;
  String? _errorMessage;
  bool _sessionExpired = false;

  DashboardSummary? _summary;
  bool _summaryAvailable = true;

  List<LeadItem> _leads = const [];
  bool _leadsAvailable = true;
  final Set<String> _connectingLeadIds = <String>{};

  List<MeetingItem> _meetings = const [];
  bool _meetingsAvailable = true;

  List<EventAlertItem> _events = const [];
  bool _eventsAvailable = true;

  List<RecentContactItem> _recentContacts = const [];
  bool _recentContactsAvailable = true;

  List<AreaLeadSnapshot> _areas = const [];
  bool _areasAvailable = true;

  // Network Search state
  NetworkSearchFilter _searchFilter = NetworkSearchFilter.profession;
  String _searchQuery = '';
  bool _isSearching = false;
  bool _searchAvailable = true;
  String? _searchError;
  List<NetworkSearchResult> _searchResults = const [];

  bool get isLoading => _isLoading;
  bool get hasLoaded => _hasLoaded;
  String? get errorMessage => _errorMessage;
  bool get sessionExpired => _sessionExpired;

  DashboardSummary? get summary => _summary;
  bool get summaryAvailable => _summaryAvailable;

  List<LeadItem> get leads => _leads;
  bool get leadsAvailable => _leadsAvailable;
  bool isConnectingLead(String id) => _connectingLeadIds.contains(id);

  List<MeetingItem> get meetings => _meetings;
  bool get meetingsAvailable => _meetingsAvailable;

  List<EventAlertItem> get events => _events;
  bool get eventsAvailable => _eventsAvailable;

  List<RecentContactItem> get recentContacts => _recentContacts;
  bool get recentContactsAvailable => _recentContactsAvailable;

  List<AreaLeadSnapshot> get areas => _areas;
  bool get areasAvailable => _areasAvailable;

  NetworkSearchFilter get searchFilter => _searchFilter;
  String get searchQuery => _searchQuery;
  bool get isSearching => _isSearching;
  bool get searchAvailable => _searchAvailable;
  String? get searchError => _searchError;
  List<NetworkSearchResult> get searchResults => _searchResults;

  Future<void> loadDashboard({bool force = false}) async {
    if (_isLoading || (_hasLoaded && !force)) {
      return;
    }

    _isLoading = true;
    _errorMessage = null;
    _sessionExpired = false;
    notifyListeners();

    final summaryFuture = repository.fetchSummary();
    final leadsFuture = repository.fetchLeads();
    final meetingsFuture = repository.fetchMeetings();
    final eventsFuture = repository.fetchEventsAndAlerts();
    final recentFuture = repository.fetchRecentContacts();
    final areasFuture = repository.fetchAreaSnapshot();

    final summaryRes = await summaryFuture;
    final leadsRes = await leadsFuture;
    final meetingsRes = await meetingsFuture;
    final eventsRes = await eventsFuture;
    final recentRes = await recentFuture;
    final areasRes = await areasFuture;

    if (summaryRes.isUnauthorized ||
        leadsRes.isUnauthorized ||
        meetingsRes.isUnauthorized ||
        eventsRes.isUnauthorized ||
        recentRes.isUnauthorized ||
        areasRes.isUnauthorized) {
      _sessionExpired = true;
      _errorMessage = 'Your session has expired. Please sign in again.';
      _isLoading = false;
      notifyListeners();
      return;
    }

    _summaryAvailable = summaryRes.isAvailable;
    _summary = summaryRes.data;

    _leadsAvailable = leadsRes.isAvailable;
    _leads = leadsRes.data ?? const [];

    _meetingsAvailable = meetingsRes.isAvailable;
    _meetings = meetingsRes.data ?? const [];

    _eventsAvailable = eventsRes.isAvailable;
    _events = eventsRes.data ?? const [];

    _recentContactsAvailable = recentRes.isAvailable;
    _recentContacts = recentRes.data ?? const [];

    _areasAvailable = areasRes.isAvailable;
    _areas = areasRes.data ?? const [];

    _errorMessage = summaryRes.errorMessage ??
        leadsRes.errorMessage ??
        meetingsRes.errorMessage ??
        eventsRes.errorMessage ??
        recentRes.errorMessage ??
        areasRes.errorMessage;

    _hasLoaded = true;
    _isLoading = false;
    notifyListeners();
  }

  void setSearchFilter(NetworkSearchFilter filter) {
    if (_searchFilter == filter) return;
    _searchFilter = filter;
    notifyListeners();
    if (_searchQuery.trim().isNotEmpty) {
      searchNetwork(_searchQuery);
    }
  }

  Future<void> searchNetwork(String rawQuery) async {
    final cleaned = rawQuery.trim();
    _searchQuery = cleaned;
    _searchError = null;

    if (cleaned.isEmpty) {
      _searchResults = const [];
      _searchAvailable = true;
      notifyListeners();
      return;
    }

    _isSearching = true;
    notifyListeners();

    final result = await repository.searchNetwork(
      query: cleaned,
      filter: _searchFilter,
    );

    if (result.isUnauthorized) {
      _sessionExpired = true;
      _searchError = 'Session expired. Please sign in again.';
    } else if (!result.isAvailable) {
      _searchAvailable = false;
      _searchResults = const [];
    } else if (result.errorMessage != null) {
      _searchAvailable = true;
      _searchError = result.errorMessage;
      _searchResults = const [];
    } else {
      _searchAvailable = true;
      _searchResults = result.data ?? const [];
    }

    _isSearching = false;
    notifyListeners();
  }

  Future<EndpointResult<bool>> connectLead(String leadId) async {
    _connectingLeadIds.add(leadId);
    notifyListeners();

    final result = await repository.connectLead(leadId);
    if (result.data == true) {
      _leads = _leads
          .map(
            (lead) => lead.id == leadId ? lead.copyWith(isConnected: true) : lead,
          )
          .toList();
    }

    _connectingLeadIds.remove(leadId);
    notifyListeners();
    return result;
  }

  Future<EndpointResult<bool>> importContacts() {
    return repository.importContacts();
  }

  void reset() {
    _isLoading = false;
    _hasLoaded = false;
    _errorMessage = null;
    _sessionExpired = false;
    _summary = null;
    _leads = const [];
    _connectingLeadIds.clear();
    _meetings = const [];
    _events = const [];
    _recentContacts = const [];
    _areas = const [];
    _searchQuery = '';
    _searchError = null;
    _searchResults = const [];
    notifyListeners();
  }
}
