import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/secure_storage_service.dart';
import 'package:frontend/features/scan_card/data/repositories/scan_card_repository.dart';
import 'package:frontend/features/scan_card/presentation/providers/scan_card_provider.dart';
import 'package:frontend/features/scan_card/presentation/screens/scan_card_page.dart';
import 'package:frontend/features/scan_card/services/card_blur_detector.dart';
import 'package:frontend/features/scan_card/services/local_card_text_parser.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

Uint8List _buildSyntheticCardBytes({
  bool minimalist = false,
  int blurRadius = 0,
}) {
  final canvas = img.Image(width: 720, height: 420);
  img.fill(canvas, color: img.ColorRgb8(248, 250, 252));

  // Border & accent bar
  img.drawRect(
    canvas,
    x1: 24,
    y1: 24,
    x2: 696,
    y2: 396,
    color: img.ColorRgb8(30, 45, 110),
    thickness: 3,
  );

  // Crisp text-like horizontal bars & blocks
  final blockCount = minimalist ? 3 : 8;
  for (int i = 0; i < blockCount; i++) {
    final y = 80 + i * 36;
    for (int x = 60; x < (minimalist ? 320 : 620); x += 18) {
      img.fillRect(
        canvas,
        x1: x,
        y1: y,
        x2: x + 10,
        y2: y + 16,
        color: img.ColorRgb8(18, 24, 40),
      );
    }
  }

  final output = blurRadius > 0
      ? img.gaussianBlur(canvas, radius: blurRadius)
      : canvas;
  return Uint8List.fromList(img.encodePng(output));
}

class _UnusedScanCardRepository extends ScanCardRepository {
  _UnusedScanCardRepository()
      : super(apiClient: ApiClient(secureStorage: SecureStorageService()));

  @override
  Future<dynamic> noSuchMethod(Invocation invocation) {
    throw StateError('Backend repository should not be called in this test');
  }
}

void main() {
  group('CardBlurDetector', () {
    test('accepts crisp business card image', () {
      final sharpBytes = _buildSyntheticCardBytes();
      final result = assessCardImageClarity(sharpBytes);

      expect(result.isBlurry, isFalse);
      expect(result.peakTileSharpness, greaterThan(55.0));
    });

    test('accepts crisp minimalist card image with sparse text', () {
      final minimalistBytes = _buildSyntheticCardBytes(minimalist: true);
      final result = assessCardImageClarity(minimalistBytes);

      expect(result.isBlurry, isFalse);
      expect(result.peakTileSharpness, greaterThan(55.0));
    });

    test('rejects blurry out-of-focus card image', () {
      final blurryBytes = _buildSyntheticCardBytes(blurRadius: 5);
      final result = assessCardImageClarity(blurryBytes);

      expect(result.isBlurry, isTrue);
      expect(result.reason, 'blurry');
    });

    test('rejects blank low-clarity card image', () {
      final blank = img.Image(width: 600, height: 350);
      img.fill(blank, color: img.ColorRgb8(240, 240, 240));
      final bytes = Uint8List.fromList(img.encodePng(blank));

      final result = assessCardImageClarity(bytes);
      expect(result.isBlurry, isTrue);
    });
  });

  group('ScanCardProvider blur gate & retake flow', () {
    test('blocks OCR when image is blurry and allows normal flow after retake',
        () async {
      bool ocrCalled = false;
      bool treatAsBlurry = true;

      final provider = ScanCardProvider(
        repository: _UnusedScanCardRepository(),
        blurChecker: (_) async => CardBlurCheckResult(
          isBlurry: treatAsBlurry,
          sharpnessScore: treatAsBlurry ? 12.0 : 240.0,
          peakTileSharpness: treatAsBlurry ? 20.0 : 480.0,
          reason: treatAsBlurry ? 'blurry' : null,
        ),
        onDeviceOcrRunner: ({required frontBytes, backBytes}) async {
          ocrCalled = true;
          return LocalCardTextParser.parse(
            frontLines: const [
              'Rohan Patel',
              'Director',
              'OptiMatrix Solutions',
              '+91 9825012345',
              'rohan@optimatrix.in',
            ],
          );
        },
      );

      // 1. Blurry scan: OCR must NOT run
      provider.setFrontImage(Uint8List.fromList([1, 2, 3]), 'blurry.jpg');
      final blurryOk = await provider.scanCard(autoCrop: true);

      expect(blurryOk, isFalse);
      expect(provider.isBlurryCard, isTrue);
      expect(provider.extractedResult, isNull);
      expect(ocrCalled, isFalse);

      // 2. Retake with clear image: OCR proceeds normally
      treatAsBlurry = false;
      provider.setFrontImage(Uint8List.fromList([4, 5, 6]), 'clear.jpg');
      expect(provider.isBlurryCard, isFalse);

      final clearOk = await provider.scanCard(autoCrop: true);
      expect(clearOk, isTrue);
      expect(provider.isBlurryCard, isFalse);
      expect(ocrCalled, isTrue);
      expect(provider.extractedResult?.fullName, 'Rohan Patel');
    });
  });

  group('ScanCardPage blurry UI', () {
    testWidgets('shows blurry warning title, description, and Retake Card button',
        (tester) async {
      final provider = ScanCardProvider(
        repository: _UnusedScanCardRepository(),
        blurChecker: (_) async => const CardBlurCheckResult(
          isBlurry: true,
          sharpnessScore: 10.0,
          peakTileSharpness: 18.0,
          reason: 'blurry',
        ),
        onDeviceOcrRunner: ({required frontBytes, backBytes}) async {
          fail('OCR should not execute for blurry images');
        },
      );

      provider.setFrontImage(Uint8List.fromList([1, 2, 3]), 'blurry.jpg');
      await provider.scanCard(autoCrop: true);

      await tester.pumpWidget(
        ChangeNotifierProvider<ScanCardProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: Scaffold(
              body: ScanCardPage(
                isActive: true,
                enableAutoCamera: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Your card image is blurry!'), findsOneWidget);
      expect(
        find.text(
          "The scanned card isn't clear enough to read. Please retake the photo to ensure all details are visible.",
        ),
        findsOneWidget,
      );
      expect(find.text('Retake Card'), findsOneWidget);
      expect(find.text('Save Contact'), findsNothing);
    });
  });
}
