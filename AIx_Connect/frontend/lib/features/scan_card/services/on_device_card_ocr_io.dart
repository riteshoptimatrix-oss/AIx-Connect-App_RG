import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';

import '../data/models/scan_card_models.dart';
import 'local_card_text_parser.dart';

class OnDeviceCardOcrService {
  OnDeviceCardOcrService._();

  static final OnDeviceCardOcrService instance = OnDeviceCardOcrService._();

  TextRecognizer? _recognizer;

  bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  TextRecognizer _getRecognizer() {
    return _recognizer ??= TextRecognizer(script: TextRecognitionScript.latin);
  }

  /// Lazily initializes ML Kit recognizer so subsequent card scans finish in <300ms.
  Future<void> warmUp() async {
    if (!isSupported) return;
    try {
      _getRecognizer();
    } catch (_) {}
  }

  Future<List<String>> _recognizeLines(
    Uint8List bytes,
    String tag,
    Directory tempDir,
  ) async {
    final file = File(
      '${tempDir.path}/aix_ocr_${tag}_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    try {
      await file.writeAsBytes(bytes, flush: false);
      final inputImage = InputImage.fromFilePath(file.path);
      final recognized = await _getRecognizer().processImage(inputImage);

      final linesWithPos = <({double top, double left, String text})>[];
      for (final block in recognized.blocks) {
        for (final line in block.lines) {
          final text = line.text.trim();
          if (text.isNotEmpty) {
            linesWithPos.add((
              top: line.boundingBox.top,
              left: line.boundingBox.left,
              text: text,
            ));
          }
        }
      }

      linesWithPos.sort((a, b) {
        final dy = (a.top - b.top).abs();
        if (dy < 12) {
          return a.left.compareTo(b.left);
        }
        return a.top.compareTo(b.top);
      });

      return linesWithPos.map((e) => e.text).toList(growable: false);
    } finally {
      try {
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
  }

  Future<({List<String> frontLines, List<String> backLines})?> extractRawLines({
    required Uint8List frontBytes,
    Uint8List? backBytes,
  }) async {
    if (!isSupported) return null;

    try {
      final tempDir = await getTemporaryDirectory();
      final frontFuture = _recognizeLines(frontBytes, 'front', tempDir);
      final backFuture = backBytes != null
          ? _recognizeLines(backBytes, 'back', tempDir)
          : Future<List<String>>.value(const []);

      final results = await Future.wait<List<String>>([
        frontFuture,
        backFuture,
      ]);
      final frontLines = results[0];
      final backLines = results[1];

      if (frontLines.isEmpty && backLines.isEmpty) {
        return null;
      }

      return (frontLines: frontLines, backLines: backLines);
    } catch (_) {
      return null;
    }
  }

  Future<ScanCardExtractResult?> extractCard({
    required Uint8List frontBytes,
    Uint8List? backBytes,
  }) async {
    final raw = await extractRawLines(
      frontBytes: frontBytes,
      backBytes: backBytes,
    );
    if (raw == null) return null;
    return LocalCardTextParser.parse(
      frontLines: raw.frontLines,
      backLines: raw.backLines,
    );
  }
}
