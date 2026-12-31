import 'package:flutter/foundation.dart';

import '../../../../core/network/api_exception.dart';
import '../../data/models/scan_card_models.dart';
import '../../data/repositories/scan_card_repository.dart';
import '../../services/card_blur_detector.dart';
import '../../services/card_frame_analyzer.dart';
import '../../services/local_card_text_parser.dart';
import '../../services/on_device_card_ocr_service.dart';

typedef OnDeviceOcrRunner = Future<ScanCardExtractResult?> Function({
  required Uint8List frontBytes,
  Uint8List? backBytes,
});

typedef CardBlurChecker = Future<CardBlurCheckResult> Function(
  Uint8List imageBytes,
);

class ScanCardProvider extends ChangeNotifier {
  ScanCardProvider({
    required this.repository,
    this.onDeviceOcrRunner,
    this.blurChecker,
  });

  final ScanCardRepository repository;
  final OnDeviceOcrRunner? onDeviceOcrRunner;
  final CardBlurChecker? blurChecker;

  Uint8List? _frontBytes;
  Uint8List? _rawFrontBytes;
  CardCorners? _frontDetectedCorners;
  String? _frontFilename;
  bool _frontAlreadyCropped = false;
  Uint8List? _backBytes;
  Uint8List? _rawBackBytes;
  CardCorners? _backDetectedCorners;
  String? _backFilename;
  bool _backAlreadyCropped = false;

  bool _isScanning = false;
  bool _isSaving = false;
  bool _isBlurryCard = false;
  bool _sessionExpired = false;

  String? _ocrError;
  String? _saveError;
  String? _saveSuccessMessage;

  ScanCardExtractResult? _extractedResult;
  SavedScannedContact? _savedContact;
  String? _activeClientRequestId;

  Uint8List? get frontBytes => _frontBytes;
  Uint8List? get rawFrontBytes => _rawFrontBytes ?? _frontBytes;
  CardCorners? get frontDetectedCorners => _frontDetectedCorners;
  String? get frontFilename => _frontFilename;
  Uint8List? get backBytes => _backBytes;
  Uint8List? get rawBackBytes => _rawBackBytes ?? _backBytes;
  CardCorners? get backDetectedCorners => _backDetectedCorners;
  String? get backFilename => _backFilename;

  bool get hasFrontImage => _frontBytes != null;
  bool get hasBackImage => _backBytes != null;
  bool get isScanning => _isScanning;
  bool get isSaving => _isSaving;
  bool get isBlurryCard => _isBlurryCard;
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
    Uint8List? rawBytes,
    CardCorners? detectedCorners,
  }) {
    _frontBytes = bytes;
    _rawFrontBytes = rawBytes ?? bytes;
    _frontDetectedCorners = detectedCorners;
    _frontFilename = filename;
    _frontAlreadyCropped = wasCropped;
    _isBlurryCard = false;
    _ocrError = null;
    notifyListeners();
  }

  void setBackImage(
    Uint8List bytes,
    String filename, {
    bool wasCropped = false,
    Uint8List? rawBytes,
    CardCorners? detectedCorners,
  }) {
    _backBytes = bytes;
    _rawBackBytes = rawBytes ?? bytes;
    _backDetectedCorners = detectedCorners;
    _backFilename = filename;
    _backAlreadyCropped = wasCropped;
    _ocrError = null;
    notifyListeners();
  }

  void removeFrontImage() {
    _frontBytes = null;
    _rawFrontBytes = null;
    _frontDetectedCorners = null;
    _frontFilename = null;
    _frontAlreadyCropped = false;
    _isBlurryCard = false;
    _ocrError = null;
    notifyListeners();
  }

  void removeBackImage() {
    _backBytes = null;
    _rawBackBytes = null;
    _backDetectedCorners = null;
    _backFilename = null;
    _backAlreadyCropped = false;
    _ocrError = null;
    notifyListeners();
  }

  void clearMessages() {
    _isBlurryCard = false;
    _ocrError = null;
    _saveError = null;
    _saveSuccessMessage = null;
    notifyListeners();
  }

  void resetAll() {
    _frontBytes = null;
    _rawFrontBytes = null;
    _frontDetectedCorners = null;
    _frontFilename = null;
    _frontAlreadyCropped = false;
    _backBytes = null;
    _rawBackBytes = null;
    _backDetectedCorners = null;
    _backFilename = null;
    _backAlreadyCropped = false;
    _isScanning = false;
    _isSaving = false;
    _isBlurryCard = false;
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
    _isBlurryCard = false;
    _ocrError = null;
    _saveError = null;
    _saveSuccessMessage = null;
    _sessionExpired = false;
    notifyListeners();

    try {
      final checker = blurChecker ?? assessCardImageClarityAsync;
      final blurResult = await checker(_frontBytes!);
      if (blurResult.isBlurry) {
        _isBlurryCard = true;
        _extractedResult = null;
        _savedContact = null;
        _isScanning = false;
        notifyListeners();
        return false;
      }

      ScanCardExtractResult? result;
      if (onDeviceOcrRunner != null) {
        result = await onDeviceOcrRunner!(
          frontBytes: _frontBytes!,
          backBytes: _backBytes,
        );
      } else if (OnDeviceCardOcrService.instance.isSupported) {
        final raw = await OnDeviceCardOcrService.instance.extractRawLines(
          frontBytes: _frontBytes!,
          backBytes: _backBytes,
        );
        if (raw == null ||
            !LocalCardTextParser.isLikelyBusinessCard(raw.frontLines)) {
          _ocrError =
              'This does not look like a business card. Please scan a valid business card with contact details.';
          _isScanning = false;
          notifyListeners();
          return false;
        }
        try {
          result = await repository
              .parseCardText(
                frontLines: raw.frontLines,
                backLines: raw.backLines,
              )
              .timeout(const Duration(seconds: 4));
        } catch (_) {
          // Instant offline/timeout fallback to pure-Dart local parser
          result = LocalCardTextParser.parse(
            frontLines: raw.frontLines,
            backLines: raw.backLines,
          );
        }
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

  Future<({bool isDuplicate, String matchReason, SavedScannedContact? existing})>
      checkDuplicate({
    required String email,
    required List<String> phoneNumbers,
  }) async {
    if (email.trim().isEmpty && phoneNumbers.isEmpty) {
      return (isDuplicate: false, matchReason: '', existing: null);
    }
    try {
      return await repository.checkDuplicateContact(
        email: email,
        phoneNumbers: phoneNumbers,
      );
    } catch (_) {
      return (isDuplicate: false, matchReason: '', existing: null);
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
    String? overrideContactId,
  }) async {
    if (_isSaving) return false;

    _isSaving = true;
    _saveError = null;
    _saveSuccessMessage = null;
    _sessionExpired = false;
    notifyListeners();

    try {
      final targetUpdateId = overrideContactId ?? _savedContact?.id;
      if (targetUpdateId != null && targetUpdateId.isNotEmpty) {
        var updated = await repository.updateContact(
          contactId: targetUpdateId,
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
        updated = await _uploadCardImageIfAvailable(updated);
        _savedContact = updated;
        _saveSuccessMessage =
            'Contact updated successfully (ID: ${updated.id}).';
      } else {
        var saved = await repository.saveContact(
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
        saved = await _uploadCardImageIfAvailable(saved);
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

  Future<SavedScannedContact> _uploadCardImageIfAvailable(
    SavedScannedContact contact,
  ) async {
    if (_frontBytes == null || _frontBytes!.isEmpty) return contact;
    try {
      return await repository.uploadCardImage(
        contactId: contact.id,
        bytes: _frontBytes!,
        filename: _frontFilename ?? 'card_front.jpg',
      );
    } catch (_) {
      // Do not fail contact save if card image upload fails
      return contact;
    }
  }
}
