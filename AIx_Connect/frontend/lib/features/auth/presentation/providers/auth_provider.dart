import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import '../../data/models/user_model.dart';
import '../../data/repositories/auth_repository.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

class AuthProvider extends ChangeNotifier {
  AuthProvider({required AuthRepository authRepository})
      : _repository = authRepository;

  final AuthRepository _repository;

  AuthStatus _status = AuthStatus.unknown;
  UserModel? _user;
  bool _isLoading = false;
  bool _isSavingProfile = false;
  String? _errorMessage;
  String? _profileErrorMessage;
  List<BusinessCategoryModel> _businessCategories =
      BusinessCategoryModel.defaultCategories;

  AuthStatus get status => _status;
  UserModel? get user => _user;
  bool get isLoading => _isLoading;
  bool get isSavingProfile => _isSavingProfile;
  String? get errorMessage => _errorMessage;
  String? get profileErrorMessage => _profileErrorMessage;
  List<BusinessCategoryModel> get businessCategories => _businessCategories;

  void clearError() {
    if (_errorMessage != null || _profileErrorMessage != null) {
      _errorMessage = null;
      _profileErrorMessage = null;
      notifyListeners();
    }
  }

  Future<void> initializeSession() async {
    _errorMessage = null;
    try {
      final restoredUser = await _repository.restoreSession();
      if (restoredUser != null) {
        _user = restoredUser;
        _status = AuthStatus.authenticated;
      } else {
        _user = null;
        _status = AuthStatus.unauthenticated;
      }
    } on ApiException catch (e) {
      _user = null;
      _status = AuthStatus.unauthenticated;
      _errorMessage = e.message;
    } catch (_) {
      _user = null;
      _status = AuthStatus.unauthenticated;
    }
    notifyListeners();
  }

  Future<bool> login({
    required String email,
    required String password,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _repository.login(
        email: email,
        password: password,
      );
      _user = response.user;
      _status = AuthStatus.authenticated;
      _isLoading = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (_) {
      _errorMessage = 'An unexpected error occurred. Please try again.';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> register({
    required String fullName,
    required String email,
    required String password,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final response = await _repository.register(
        fullName: fullName,
        email: email,
        password: password,
      );
      _user = response.user;
      _status = AuthStatus.authenticated;
      _isLoading = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (_) {
      _errorMessage = 'An unexpected error occurred. Please try again.';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> loadBusinessCategories() async {
    _businessCategories = await _repository.fetchBusinessCategories();
    notifyListeners();
  }

  Future<bool> selectUserType(String userType) async {
    _isSavingProfile = true;
    _profileErrorMessage = null;
    notifyListeners();

    try {
      final updated = await _repository.updateUserType(userType);
      _user = updated;
      _isSavingProfile = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _profileErrorMessage = e.message;
      _isSavingProfile = false;
      notifyListeners();
      return false;
    } catch (_) {
      _profileErrorMessage = 'Could not save your profile type. Please try again.';
      _isSavingProfile = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> saveBusinessProfile(BusinessProfileModel profile) async {
    _isSavingProfile = true;
    _profileErrorMessage = null;
    notifyListeners();

    try {
      final updated = await _repository.saveBusinessProfile(profile);
      _user = updated;
      _isSavingProfile = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _profileErrorMessage = e.message;
      _isSavingProfile = false;
      notifyListeners();
      return false;
    } catch (_) {
      _profileErrorMessage =
          'Could not save Business Profile. Please check your entries and try again.';
      _isSavingProfile = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> uploadAvatar({
    required Uint8List bytes,
    required String filename,
    required String contentType,
  }) async {
    _isSavingProfile = true;
    _profileErrorMessage = null;
    notifyListeners();

    try {
      final updated = await _repository.uploadAvatar(
        bytes: bytes,
        filename: filename,
        contentType: contentType,
      );
      _user = updated;
      _isSavingProfile = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _profileErrorMessage = e.message;
      _isSavingProfile = false;
      notifyListeners();
      return false;
    } catch (_) {
      _profileErrorMessage = 'Could not upload profile image. Please try again.';
      _isSavingProfile = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> removeAvatar() async {
    _isSavingProfile = true;
    _profileErrorMessage = null;
    notifyListeners();

    try {
      final updated = await _repository.removeAvatar();
      _user = updated;
      _isSavingProfile = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _profileErrorMessage = e.message;
      _isSavingProfile = false;
      notifyListeners();
      return false;
    } catch (_) {
      _profileErrorMessage = 'Could not remove profile image. Please try again.';
      _isSavingProfile = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    _isLoading = true;
    notifyListeners();

    await _repository.logout();
    _user = null;
    _status = AuthStatus.unauthenticated;
    _errorMessage = null;
    _isLoading = false;
    notifyListeners();
  }
}
