import 'dart:typed_data';

class NativeCardScannerService {
  NativeCardScannerService._();

  static final NativeCardScannerService instance = NativeCardScannerService._();

  bool get isSupported => false;

  Future<Uint8List?> scanCard({bool allowGallery = true}) async => null;
}
