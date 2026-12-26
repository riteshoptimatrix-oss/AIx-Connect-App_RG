import 'dart:io';

import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:flutter/foundation.dart';

class NativeCardScannerService {
  NativeCardScannerService._();

  static final NativeCardScannerService instance = NativeCardScannerService._();

  bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Opens the native Google ML Kit Document Scanner (Android) or Apple
  /// VisionKit Document Camera (iOS) with auto-edge detection, perspective
  /// correction, and optional gallery import.
  Future<Uint8List?> scanCard({bool allowGallery = true}) async {
    if (!isSupported) return null;

    final result = await CunningDocumentScanner.scanDocuments(
      noOfPages: 1,
      scannerSource: allowGallery
          ? ScannerSource.cameraAndGallery
          : ScannerSource.camera,
      output: ScanOutput.images,
      androidScannerMode: AndroidScannerMode.full,
    );

    if (result == null || result.images.isEmpty) {
      return null;
    }

    final file = File(result.images.first);
    if (!await file.exists()) {
      return null;
    }
    return file.readAsBytes();
  }
}
