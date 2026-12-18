import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import '../../data/models/company_media_models.dart';
import '../../data/repositories/company_media_repository.dart';

class CompanyMediaProvider extends ChangeNotifier {
  CompanyMediaProvider({required this.repository});

  final CompanyMediaRepository repository;

  List<CompanyMediaItemModel> _myMedia = const [];
  Map<String, int> _myCountsByType = const {};
  String _selectedTypeFilter = 'all';
  bool _isLoadingMyMedia = false;
  bool _isUploading = false;
  bool _hasLoaded = false;
  String? _errorMessage;
  String? _cachedToken;

  List<CompanyMediaItemModel> get myMedia => _myMedia;
  Map<String, int> get myCountsByType => _myCountsByType;
  String get selectedTypeFilter => _selectedTypeFilter;
  bool get isLoadingMyMedia => _isLoadingMyMedia;
  bool get isUploading => _isUploading;
  bool get hasLoaded => _hasLoaded;
  String? get errorMessage => _errorMessage;
  String? get cachedToken => _cachedToken;

  List<CompanyMediaItemModel> get filteredMyMedia {
    if (_selectedTypeFilter == 'all') return _myMedia;
    return _myMedia.where((m) => m.mediaType == _selectedTypeFilter).toList();
  }

  Future<String?> ensureToken() async {
    _cachedToken = await repository.getAccessToken();
    return _cachedToken;
  }

  void setTypeFilter(String filter) {
    if (_selectedTypeFilter == filter) return;
    _selectedTypeFilter = filter;
    notifyListeners();
  }

  Future<void> loadMyMedia({bool force = false}) async {
    if (_isLoadingMyMedia) return;
    if (_hasLoaded && !force) return;

    _isLoadingMyMedia = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _cachedToken ??= await repository.getAccessToken();
      final res = await repository.fetchMyMedia();
      _myMedia = res.items;
      _myCountsByType = res.countsByType;
      _hasLoaded = true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
    } catch (_) {
      _errorMessage = 'Unable to load company documents and media.';
    } finally {
      _isLoadingMyMedia = false;
      notifyListeners();
    }
  }

  Future<CompanyMediaItemModel?> uploadMedia({
    required Uint8List bytes,
    required String filename,
    String title = '',
    String description = '',
    String mediaType = '',
    String visibility = 'network',
    String? contactId,
  }) async {
    if (_isUploading) return null;
    _isUploading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _cachedToken ??= await repository.getAccessToken();
      final created = await repository.uploadMedia(
        bytes: bytes,
        filename: filename,
        title: title,
        description: description,
        mediaType: mediaType,
        visibility: visibility,
        contactId: contactId,
      );
      if (contactId == null || contactId.isEmpty) {
        _myMedia = [created, ..._myMedia];
        await loadMyMedia(force: true);
      }
      return created;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return null;
    } catch (_) {
      _errorMessage = 'Upload failed. Please try again.';
      notifyListeners();
      return null;
    } finally {
      _isUploading = false;
      notifyListeners();
    }
  }

  Future<bool> updateMedia(
    String mediaId, {
    String? title,
    String? description,
    String? mediaType,
    String? visibility,
  }) async {
    _errorMessage = null;
    try {
      final updated = await repository.updateMedia(
        mediaId,
        title: title,
        description: description,
        mediaType: mediaType,
        visibility: visibility,
      );
      _myMedia =
          _myMedia.map((m) => m.id == mediaId ? updated : m).toList();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _errorMessage = 'Could not update media details.';
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteMedia(String mediaId) async {
    _errorMessage = null;
    try {
      await repository.deleteMedia(mediaId);
      _myMedia = _myMedia.where((m) => m.id != mediaId).toList();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (_) {
      _errorMessage = 'Could not delete media item.';
      notifyListeners();
      return false;
    }
  }

  Future<PersonCompanyMediaExplorerResult?> explorePersonMedia({
    String? ownerUserId,
    String? contactId,
  }) async {
    _errorMessage = null;
    try {
      _cachedToken ??= await repository.getAccessToken();
      return await repository.explorePersonMedia(
        ownerUserId: ownerUserId,
        contactId: contactId,
      );
    } on ApiException catch (e) {
      _errorMessage = e.message;
      return null;
    } catch (_) {
      _errorMessage = 'Could not load company profile & media.';
      return null;
    }
  }
}
