import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import '../../data/models/scan_card_models.dart';
import '../../data/repositories/scan_card_repository.dart';
import '../../services/on_device_card_ocr_service.dart';

typedef OnDeviceOcrRunner = Future<ScanCardExtractResult?> Function({
  required Uint8List frontBytes,
  Uint8List? backBytes,
});

class ScanCardProvider extends ChangeNotifier {
  ScanCardProvider({
    required this.repository,
    this.onDeviceOcrRunner,
  });

  final ScanCardRepository repository;
  final OnDeviceOcrRunner? onDeviceOcrRunner;

  Uint8List? _frontBytes;
  String? _frontFilename;
  bool _frontAlreadyCropped = false;
  Uint8List? _backBytes;
  String? _backFilename;
  bool _backAlreadyCropped = false;

  bool _isScanning = false;
  bool _isSaving = false;
  bool _sessionExpired = false;

  String? _ocrError;
  String? _saveError;
  String? _saveSuccessMessage;

  ScanCardExtractResult? _extractedResult;
  SavedScannedContact? _savedContact;
  String? _activeClientRequestId;

  Uint8List? get frontBytes => _frontBytes;
  String? get frontFilename => _frontFilename;
  Uint8List? get backBytes => _backBytes;
  String? get backFilename => _backFilename;

  bool get hasFrontImage => _frontBytes != null;
  bool get hasBackImage => _backBytes != null;
  bool get isScanning => _isScanning;
  bool get isSaving => _isSaving;
  bool get sessionExpired => _sessionExpired;

  String? get ocrError => _ocrError;
  String? get saveError => _saveError;
  String? get saveSuccessMessage => _saveSuccessMessage;

  ScanCardExtractResult? get extractedResult => _extractedResult;
  SavedScannedContact? get savedContact => _savedContact;

  void setFrontImage(
    Uint8List bytes,
    String filename, {
    bool wasCropped = false,
  }) {
    _frontBytes = bytes;
    _frontFilename = filename;
    _frontAlreadyCropped = wasCropped;
    _ocrError = null;
    notifyListeners();
  }

  void setBackImage(
    Uint8List bytes,
    String filename, {
    bool wasCropped = false,
  }) {
    _backBytes = bytes;
    _backFilename = filename;
    _backAlreadyCropped = wasCropped;
    _ocrError = null;
    notifyListeners();
  }

  void removeFrontImage() {
    _frontBytes = null;
    _frontFilename = null;
    _frontAlreadyCropped = false;
    _ocrError = null;
    notifyListeners();
  }

  void removeBackImage() {
    _backBytes = null;
    _backFilename = null;
    _backAlreadyCropped = false;
    _ocrError = null;
    notifyListeners();
  }

  void clearMessages() {
    _ocrError = null;
    _saveError = null;
    _saveSuccessMessage = null;
    notifyListeners();
  }

  void resetAll() {
    _frontBytes = null;
    _frontFilename = null;
    _frontAlreadyCropped = false;
    _backBytes = null;
    _backFilename = null;
    _backAlreadyCropped = false;
    _isScanning = false;
    _isSaving = false;
    _ocrError = null;
    _saveError = null;
    _saveSuccessMessage = null;
    _extractedResult = null;
    _savedContact = null;
    _activeClientRequestId = null;
    notifyListeners();
  }

  Future<bool> scanCard({bool autoCrop = false}) async {
    if (_frontBytes == null || _frontFilename == null) {
      _ocrError = 'Please capture or upload the front side of the business card.';
      notifyListeners();
      return false;
    }

    _isScanning = true;
    _ocrError = null;
    _saveError = null;
    _saveSuccessMessage = null;
    _sessionExpired = false;
    notifyListeners();

    try {
      ScanCardExtractResult? result;
      if (onDeviceOcrRunner != null) {
        result = await onDeviceOcrRunner!(
          frontBytes: _frontBytes!,
          backBytes: _backBytes,
        );
      } else if (OnDeviceCardOcrService.instance.isSupported) {
        result = await OnDeviceCardOcrService.instance.extractCard(
          frontBytes: _frontBytes!,
          backBytes: _backBytes,
        );
      }

      result ??= await repository.scanCard(
        frontBytes: _frontBytes!,
        frontFilename: _frontFilename!,
        backBytes: _backBytes,
        backFilename: _backFilename,
        autoCrop: autoCrop,
        frontAlreadyCropped: _frontAlreadyCropped,
        backAlreadyCropped: _backAlreadyCropped,
      );
      _extractedResult = result;
      _savedContact = null;
      _activeClientRequestId =
          'scan-${DateTime.now().microsecondsSinceEpoch}';
      _isScanning = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        _sessionExpired = true;
      }
      _ocrError = e.message;
      _isScanning = false;
      notifyListeners();
      return false;
    } catch (_) {
      _ocrError = 'Unexpected error occurred during OCR processing.';
      _isScanning = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> saveOrUpdateContact({
    required String fullName,
    required String company,
    required String designation,
    required List<String> phoneNumbers,
    required String email,
    required String website,
    required String address,
    required String otherInfo,
    String area = '',
    String plotNo = '',
  }) async {
    if (_isSaving) return false;

    _isSaving = true;
    _saveError = null;
    _saveSuccessMessage = null;
    _sessionExpired = false;
    notifyListeners();

    try {
      if (_savedContact != null) {
        final updated = await repository.updateContact(
          contactId: _savedContact!.id,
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
        );
        _savedContact = updated;
        _saveSuccessMessage =
            'Contact updated successfully (ID: ${updated.id}).';
      } else {
        final saved = await repository.saveContact(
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
          rawFrontText: _extractedResult?.rawFrontText ?? '',
          rawBackText: _extractedResult?.rawBackText ?? '',
          clientRequestId: _activeClientRequestId,
        );
        _savedContact = saved;
        _saveSuccessMessage =
            'Contact saved to your network (ID: ${saved.id}).';
      }

      _isSaving = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        _sessionExpired = true;
      }
      _saveError = e.message;
      _isSaving = false;
      notifyListeners();
      return false;
    } catch (_) {
      _saveError = 'Failed to save contact. Please try again.';
      _isSaving = false;
      notifyListeners();
      return false;
    }
  }
}
