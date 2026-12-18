import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import '../../../scan_card/data/models/scan_card_models.dart';
import '../../data/repositories/contacts_repository.dart';

class ContactsProvider extends ChangeNotifier {
  ContactsProvider({required this.repository});

  final ContactsRepository repository;

  List<SavedScannedContact> _contacts = const [];
  bool _isLoading = false;
  bool _isSaving = false;
  bool _hasLoaded = false;
  bool _sessionExpired = false;
  String? _errorMessage;
  String _searchQuery = '';

  List<SavedScannedContact> get contacts => _contacts;
  bool get isLoading => _isLoading;
  bool get isSaving => _isSaving;
  bool get hasLoaded => _hasLoaded;
  bool get sessionExpired => _sessionExpired;
  String? get errorMessage => _errorMessage;
  String get searchQuery => _searchQuery;

  Future<void> loadContacts({bool force = false, String? query}) async {
    if (_isLoading) return;
    if (_hasLoaded && !force && query == null) return;

    if (query != null) {
      _searchQuery = query.trim();
    }

    _isLoading = true;
    _errorMessage = null;
    _sessionExpired = false;
    notifyListeners();

    try {
      _contacts = await repository.fetchContacts(query: _searchQuery);
      _hasLoaded = true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        _sessionExpired = true;
      }
      _errorMessage = e.message;
    } catch (_) {
      _errorMessage = 'Unable to load contacts right now.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<SavedScannedContact?> addManualContact({
    required String fullName,
    String company = '',
    String designation = '',
    List<String> phoneNumbers = const [],
    String email = '',
    String website = '',
    String address = '',
    String otherInfo = '',
    String area = '',
    String plotNo = '',
    double? latitude,
    double? longitude,
    String mapUrl = '',
  }) async {
    if (_isSaving) return null;

    _isSaving = true;
    _errorMessage = null;
    _sessionExpired = false;
    notifyListeners();

    try {
      final created = await repository.createContact(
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
        clientRequestId: 'manual-${DateTime.now().microsecondsSinceEpoch}',
      );
      _contacts = [created, ..._contacts];
      _hasLoaded = true;
      return created;
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        _sessionExpired = true;
      }
      _errorMessage = e.message;
      return null;
    } catch (_) {
      _errorMessage = 'Failed to save contact. Please try again.';
      return null;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  Future<bool> deleteContact(String contactId) async {
    try {
      await repository.deleteContact(contactId);
      _contacts = _contacts.where((c) => c.id != contactId).toList();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        _sessionExpired = true;
      }
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _errorMessage = 'Failed to delete contact.';
      notifyListeners();
      return false;
    }
  }
}
