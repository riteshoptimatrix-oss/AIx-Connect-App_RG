import 'dart:typed_data';

import '../data/models/scan_card_models.dart';

class OnDeviceCardOcrService {
  OnDeviceCardOcrService._();

  static final OnDeviceCardOcrService instance = OnDeviceCardOcrService._();

  bool get isSupported => false;

  Future<void> warmUp() async {}

  Future<({List<String> frontLines, List<String> backLines})?> extractRawLines({
    required Uint8List frontBytes,
    Uint8List? backBytes,
  }) async {
    return null;
  }

  Future<ScanCardExtractResult?> extractCard({
    required Uint8List frontBytes,
    Uint8List? backBytes,
  }) async {
    return null;
  }
}
