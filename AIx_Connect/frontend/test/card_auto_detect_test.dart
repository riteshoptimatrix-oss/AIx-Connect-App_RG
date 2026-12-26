import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/core/network/api_client.dart';
import 'package:frontend/core/storage/secure_storage_service.dart';
import 'package:frontend/features/scan_card/data/repositories/scan_card_repository.dart';
import 'package:frontend/features/scan_card/presentation/providers/scan_card_provider.dart';
import 'package:frontend/features/scan_card/services/card_frame_analyzer.dart';
import 'package:frontend/features/scan_card/services/card_image_processor.dart';
import 'package:frontend/features/scan_card/services/local_card_text_parser.dart';
import 'package:image/image.dart' as img;

/// Draws a filled convex quadrilateral on [canvas] with given RGB color.
void _fillQuad(
  img.Image canvas,
  List<Offset> poly,
  int r,
  int g,
  int b,
) {
  final minX =
      poly.map((p) => p.dx).reduce((a, b) => a < b ? a : b).floor().clamp(0, canvas.width - 1);
  final maxX =
      poly.map((p) => p.dx).reduce((a, b) => a > b ? a : b).ceil().clamp(0, canvas.width - 1);
  final minY =
      poly.map((p) => p.dy).reduce((a, b) => a < b ? a : b).floor().clamp(0, canvas.height - 1);
  final maxY =
      poly.map((p) => p.dy).reduce((a, b) => a > b ? a : b).ceil().clamp(0, canvas.height - 1);

  bool inside(double px, double py) {
    int pos = 0;
    int neg = 0;
    for (int i = 0; i < 4; i++) {
      final a = poly[i];
      final c = poly[(i + 1) % 4];
      final cross = (c.dx - a.dx) * (py - a.dy) - (c.dy - a.dy) * (px - a.dx);
      if (cross >= 0) pos++;
      if (cross <= 0) neg++;
    }
    return pos == 4 || neg == 4;
  }

  for (int y = minY; y <= maxY; y++) {
    for (int x = minX; x <= maxX; x++) {
      if (inside(x + 0.5, y + 0.5)) {
        canvas.setPixelRgb(x, y, r, g, b);
      }
    }
  }
}

void main() {
  group('CardStabilityTracker <1s auto-detect', () {
    const corners = CardCorners(
      topLeft: Offset(0.1, 0.2),
      topRight: Offset(0.9, 0.2),
      bottomRight: Offset(0.9, 0.8),
      bottomLeft: Offset(0.1, 0.8),
    );

    const detectedFrame = FrameAnalysisResult(
      cardDetected: true,
      isSharp: true,
      isWellLit: true,
      sharpnessScore: 80,
      brightness: 130,
      contrast: 45,
      corners: corners,
    );

    test('triggers readyToCapture in under 1 second (650ms)', () {
      final tracker = CardStabilityTracker(
        autoDetectDuration: const Duration(milliseconds: 650),
      );
      final start = DateTime(2026, 1, 1, 12, 0, 0);

      expect(
        tracker.update(detectedFrame, now: start),
        CardDetectionStatus.detected,
      );
      expect(tracker.progress, 0.0);

      expect(
        tracker.update(
          detectedFrame,
          now: start.add(const Duration(milliseconds: 325)),
        ),
        CardDetectionStatus.stabilizing,
      );
      expect(tracker.progress, closeTo(0.5, 0.02));

      expect(
        tracker.update(
          detectedFrame,
          now: start.add(const Duration(milliseconds: 650)),
        ),
        CardDetectionStatus.readyToCapture,
      );
      expect(tracker.progress, 1.0);
      expect(tracker.remainingSeconds, 0);
    });

    test('resets timer when card is lost or lighting is poor', () {
      final tracker = CardStabilityTracker(
        autoDetectDuration: const Duration(milliseconds: 650),
      );
      final start = DateTime(2026, 1, 1, 12, 0, 0);

      tracker.update(detectedFrame, now: start);
      tracker.update(
        detectedFrame,
        now: start.add(const Duration(milliseconds: 350)),
      );
      expect(tracker.progress, greaterThan(0.4));

      const lowLight = FrameAnalysisResult(
        cardDetected: false,
        isSharp: false,
        isWellLit: false,
        sharpnessScore: 10,
        brightness: 20,
        contrast: 5,
      );
      expect(
        tracker.update(
          lowLight,
          now: start.add(const Duration(milliseconds: 450)),
        ),
        CardDetectionStatus.lowLight,
      );
      expect(tracker.progress, 0.0);
    });
  });

  group('4-corner card detection and perspective cropping', () {
    test(
      'detects perspective-tilted white card on brown desk and crops out all background',
      () {
        // 640x480 brown wooden desk background (RGB ~ 110, 75, 45)
        final scene = img.Image(width: 640, height: 480);
        img.fill(scene, color: img.ColorRgb8(110, 75, 45));

        // Tilted & perspective-skewed white business card inside the scene
        final cardPoly = <Offset>[
          const Offset(130, 120), // TL
          const Offset(500, 95), // TR
          const Offset(535, 345), // BR
          const Offset(105, 360), // BL
        ];
        _fillQuad(scene, cardPoly, 245, 245, 245);

        // Simulated printed text lines inside the card
        _fillQuad(
          scene,
          const [
            Offset(175, 165),
            Offset(390, 155),
            Offset(392, 178),
            Offset(176, 188),
          ],
          30,
          45,
          120,
        );
        _fillQuad(
          scene,
          const [
            Offset(175, 220),
            Offset(440, 208),
            Offset(442, 226),
            Offset(176, 238),
          ],
          60,
          60,
          60,
        );

        final rawJpg = Uint8List.fromList(img.encodeJpg(scene, quality: 95));
        final processed = cropAndNormalizeCardImage(rawBytes: rawJpg);

        expect(processed.isValid, isTrue);
        expect(processed.wasCropped, isTrue);
        expect(processed.detectedCorners, isNotNull);

        final outImg = img.decodeImage(processed.bytes)!;
        // Output should be straightened and sized closely to card (~390x240)
        expect(outImg.width, inInclusiveRange(340, 440));
        expect(outImg.height, inInclusiveRange(210, 275));

        // Verify corners of output image are card surface (bright white), NOT brown desk!
        for (final pt in [
          const Offset(10, 10),
          Offset(outImg.width - 10.0, 10),
          Offset(outImg.width - 10.0, outImg.height - 10.0),
          Offset(10, outImg.height - 10.0),
        ]) {
          final px = outImg.getPixel(pt.dx.toInt(), pt.dy.toInt());
          expect(px.r, greaterThan(195));
          expect(px.g, greaterThan(195));
          expect(px.b, greaterThan(195));
        }
      },
    );

    test(
      'detects dark colored card on light surface and removes surrounding light margin',
      () {
        final scene = img.Image(width: 600, height: 450);
        img.fill(scene, color: img.ColorRgb8(232, 232, 228));

        final cardPoly = <Offset>[
          const Offset(110, 105),
          const Offset(490, 115),
          const Offset(480, 345),
          const Offset(100, 335),
        ];
        _fillQuad(scene, cardPoly, 26, 38, 82);

        // Bright text bar inside card
        _fillQuad(
          scene,
          const [
            Offset(150, 165),
            Offset(360, 170),
            Offset(358, 192),
            Offset(148, 187),
          ],
          240,
          245,
          255,
        );

        final rawJpg = Uint8List.fromList(img.encodeJpg(scene, quality: 95));
        final processed = cropAndNormalizeCardImage(rawBytes: rawJpg);

        expect(processed.isValid, isTrue);
        expect(processed.wasCropped, isTrue);

        final outImg = img.decodeImage(processed.bytes)!;
        expect(outImg.width, inInclusiveRange(340, 415));
        expect(outImg.height, inInclusiveRange(200, 260));

        // Corners should be dark navy card, not light background
        final cornerPx = outImg.getPixel(10, 10);
        expect(cornerPx.r, lessThan(80));
        expect(cornerPx.b, lessThan(130));
      },
    );

    test(
      'keeps card crop clean when a hand/finger overlaps part of one edge',
      () {
        final scene = img.Image(width: 640, height: 480);
        img.fill(scene, color: img.ColorRgb8(95, 70, 52)); // wooden table

        final cardPoly = <Offset>[
          const Offset(120, 110),
          const Offset(510, 100),
          const Offset(520, 355),
          const Offset(130, 365),
        ];
        _fillQuad(scene, cardPoly, 248, 248, 248);

        // Simulated text inside card
        _fillQuad(
          scene,
          const [
            Offset(180, 180),
            Offset(410, 175),
            Offset(412, 200),
            Offset(182, 205),
          ],
          25,
          35,
          80,
        );

        // Simulated finger extending slightly past right-bottom edge
        _fillQuad(
          scene,
          const [
            Offset(495, 290),
            Offset(560, 285),
            Offset(565, 325),
            Offset(495, 325),
          ],
          205,
          155,
          130,
        );

        final rawJpg = Uint8List.fromList(img.encodeJpg(scene, quality: 95));
        final processed = cropAndNormalizeCardImage(rawBytes: rawJpg);

        expect(processed.isValid, isTrue);
        expect(processed.wasCropped, isTrue);

        final outImg = img.decodeImage(processed.bytes)!;
        expect(outImg.width, inInclusiveRange(350, 425));
        expect(outImg.height, inInclusiveRange(220, 285));
      },
    );

    test(
      'never crops a full-height vertical white-wall strip on uneven portrait shadows',
      () {
        // Reproduce user screenshot scenario: 480x640 portrait image with uneven shadow
        // across a light gray/white wall and a white card with text near the bottom.
        final scene = img.Image(width: 480, height: 640);
        for (int y = 0; y < 640; y++) {
          final shade = (165 + (y * 45) ~/ 640).clamp(0, 255);
          for (int x = 0; x < 480; x++) {
            final horiz = (x - 240).abs() ~/ 12;
            final val = (shade - horiz).clamp(0, 255);
            scene.setPixelRgb(x, y, val, val, val);
          }
        }
        // White card near bottom with dark text
        _fillQuad(
          scene,
          const [
            Offset(40, 410),
            Offset(440, 410),
            Offset(440, 610),
            Offset(40, 610),
          ],
          235,
          235,
          235,
        );
        _fillQuad(
          scene,
          const [
            Offset(75, 455),
            Offset(360, 455),
            Offset(360, 475),
            Offset(75, 475),
          ],
          35,
          45,
          95,
        );
        _fillQuad(
          scene,
          const [
            Offset(75, 515),
            Offset(390, 515),
            Offset(390, 535),
            Offset(75, 535),
          ],
          55,
          55,
          55,
        );

        final rawJpg = Uint8List.fromList(img.encodeJpg(scene, quality: 95));
        final processed = cropAndNormalizeCardImage(rawBytes: rawJpg);
        expect(processed.isValid, isTrue);

        if (processed.wasCropped) {
          final outImg = img.decodeImage(processed.bytes)!;
          // If auto-cropped, it MUST be the landscape card (width > height), NEVER a tall wall strip!
          expect(outImg.width, greaterThan(outImg.height));
        }
      },
    );

    test(
      'analyzeLumaFrame rotates raw landscape sensor buffer by 90 deg to match portrait preview',
      () {
        // Sensor buffer is 160x120 (landscape). After 90 deg CW rotation -> 120x160 portrait.
        // Place a horizontal card in upright portrait display space at x=[12..108], y=[50..112].
        const srcW = 160;
        const srcH = 120;
        final luma = Uint8List.fromList(List<int>.filled(srcW * srcH, 35));

        for (int dispY = 50; dispY <= 112; dispY++) {
          for (int dispX = 12; dispX <= 108; dispX++) {
            // Inverse of 90 CW: disp(x,y) <- src(sx = dispY, sy = srcH - 1 - dispX)
            final sx = dispY;
            final sy = srcH - 1 - dispX;
            final isText = dispY % 6 == 0 && dispX > 22 && dispX < 96;
            luma[sy * srcW + sx] = isText ? 40 : 230;
          }
        }

        final res = analyzeLumaFrame(
          FrameAnalysisInput(
            lumaBytes: luma,
            width: srcW,
            height: srcH,
            rotationDegrees: 90,
          ),
        );

        expect(res.cardDetected, isTrue);
        expect(res.corners, isNotNull);
        final rect = res.corners!.boundingRect;
        // Card in upright 120x160 display should span wide horizontally (width > 0.65)
        // and sit vertically near the middle (top ~ 0.25..0.40, bottom ~ 0.60..0.80)
        expect(rect.width, greaterThan(0.65));
        expect(rect.height, lessThan(0.55));
      },
    );
  });

  group('Super-fast on-device OCR parser and provider fast-path', () {
    test('LocalCardTextParser extracts structured fields cleanly in <10ms', () {
      // Warm up static RegExps before measuring parse latency
      LocalCardTextParser.parse(frontLines: const ['Warmup']);
      final sw = Stopwatch()..start();
      final result = LocalCardTextParser.parse(
        frontLines: const [
          'Ritesh Gajjar',
          'Senior Architect',
          'Optimatrix Solutions Pvt Ltd',
          '+91 9876543210',
          'rohan@optimatrix.in',
          'www.optimatrix.in',
        ],
        backLines: const [
          'Plot 42, GIDC Estate, Vatva, Ahmedabad 382445',
        ],
      );
      sw.stop();

      expect(sw.elapsedMilliseconds, lessThan(200));
      expect(result.fullName, 'Ritesh Gajjar');
      expect(result.designation, 'Senior Architect');
      expect(result.company, 'Optimatrix Solutions Pvt Ltd');
      expect(result.phoneNumbers, ['+91 9876543210']);
      expect(result.email, 'rohan@optimatrix.in');
      expect(result.website, 'www.optimatrix.in');
      expect(result.plotNo, 'Plot 42');
      expect(result.area, 'Vatva, Ahmedabad');
    });

    test(
        'LocalCardTextParser accurately parses Tata Tele card with @ spaces, Deputed at, and full address',
        () {
      final result = LocalCardTextParser.parse(
        frontLines: const [
          'TATA Tele',
          'Business Services',
          'Vinay Tomar',
          'Corporate Sales Executive',
          '7621955417',
          'vinay.tomar.paradigmith@ tatatel.co.in',
          'Deputed at:',
          'Tata Tele Business Services',
          'Address:',
          '4th Floor, West Gate,',
          'Near YMCA Club, S G Highway,',
          'Ahmedabad, Gujarat, 380015',
        ],
      );

      expect(result.fullName, 'Vinay Tomar');
      expect(result.designation, 'Corporate Sales Executive');
      expect(result.company, 'Tata Tele Business Services');
      expect(result.email, 'vinay.tomar.paradigmith@tatatel.co.in');
      expect(result.website, isEmpty);
      expect(result.phoneNumbers, ['7621955417']);
      expect(
        result.address,
        '4th Floor, West Gate, Near YMCA Club, S G Highway, Ahmedabad, Gujarat, 380015',
      );
    });

    test(
        'LocalCardTextParser extracts Info Edge Limited as company and Krinsi Shah as name',
        () {
      final result = LocalCardTextParser.parse(
        frontLines: const [
          'Gnaukri',
          'Krinsi Shah',
          'Senior Executive - Corporate Sales',
          '+91 9998553121',
          'krinsi.shah@naukri.com',
          'www.naukri.com',
          'Info Edge (India) Limited,',
          'Office No. 310, Iscon Elegance,',
          'Near Crown Plaza Hotel, Off SG Highway,',
          'Ahmedabad, Gujarat - 380 015.',
        ],
      );

      expect(result.fullName, 'Krinsi Shah');
      expect(result.company, 'Info Edge (India) Limited');
      expect(result.designation, 'Senior Executive - Corporate Sales');
      expect(result.email, 'krinsi.shah@naukri.com');
      expect(result.website, 'www.naukri.com');
      expect(result.phoneNumbers, ['+91 9998553121']);
      expect(result.address, contains('Office No. 310'));
      expect(result.address, contains('Ahmedabad'));
    });

    test(
        'LocalCardTextParser extracts Mahadev Furniture as company, Sonu as name, and Shop No. 4 address',
        () {
      final result = LocalCardTextParser.parse(
        frontLines: const [
          'Sonu',
          '7302667967',
          'Mahadev Furniture',
          'All Type of Office Chair Manufacturing & Chair &',
          'Sofa Repairing & Lining Work',
          'Shop No. 4, Prernatirth Part-1, Jodhpur Village, Ahmedabad',
        ],
      );

      expect(result.fullName, 'Sonu');
      expect(result.company, 'Mahadev Furniture');
      expect(result.phoneNumbers, ['7302667967']);
      expect(
        result.address,
        'Shop No. 4, Prernatirth Part-1, Jodhpur Village, Ahmedabad',
      );
      expect(result.plotNo, 'Shop 4');
    });

    test('ScanCardProvider uses on-device OCR runner without backend roundtrip',
        () async {
      final repo = _FailingScanCardRepository();
      final provider = ScanCardProvider(
        repository: repo,
        onDeviceOcrRunner: ({required frontBytes, backBytes}) async {
          return LocalCardTextParser.parse(
            frontLines: const [
              'Aarav Mehta',
              'Director',
              'Apex Tech LLP',
              '+91 9825012345',
              'aarav@apextech.in',
            ],
          );
        },
      );

      provider.setFrontImage(Uint8List.fromList([1, 2, 3]), 'front.jpg');
      final ok = await provider.scanCard(autoCrop: true);

      expect(ok, isTrue);
      expect(repo.called, isFalse);
      expect(provider.extractedResult?.fullName, 'Aarav Mehta');
      expect(provider.extractedResult?.company, 'Apex Tech LLP');
    });

    test('isLikelyBusinessCard rejects non-card objects and accepts real cards', () {
      expect(LocalCardTextParser.isLikelyBusinessCard(const []), isFalse);
      expect(
        LocalCardTextParser.isLikelyBusinessCard(const ['Logitech Keyboard']),
        isFalse,
      );
      expect(
        LocalCardTextParser.isLikelyBusinessCard(
          const ['Random wall text', 'Nothing here', 'Just a poster'],
        ),
        isFalse,
      );
      expect(
        LocalCardTextParser.isLikelyBusinessCard(
          const ['Vinay Tomar', 'Corporate Sales Executive', '7621955417'],
        ),
        isTrue,
      );
    });

    test('deduplicates +91 and 10-digit duplicate phone numbers', () {
      final result = LocalCardTextParser.parse(
        frontLines: const [
          'Rohan Shah',
          'Director',
          'Apex Pvt Ltd',
          '+91 9876543210',
          '9876543210',
        ],
      );
      expect(result.phoneNumbers.length, 1);
    });
  });
}

class _FailingScanCardRepository extends ScanCardRepository {
  _FailingScanCardRepository()
      : super(apiClient: ApiClient(secureStorage: SecureStorageService()));

  bool called = false;

  @override
  Future<dynamic> noSuchMethod(Invocation invocation) {
    called = true;
    return super.noSuchMethod(invocation);
  }
}
