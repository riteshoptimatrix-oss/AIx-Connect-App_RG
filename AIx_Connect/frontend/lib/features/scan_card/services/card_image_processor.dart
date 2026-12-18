import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'card_frame_analyzer.dart';

class ProcessedCardImage {
  const ProcessedCardImage({
    required this.bytes,
    required this.isValid,
    this.errorMessage,
  });

  final Uint8List bytes;
  final bool isValid;
  final String? errorMessage;
}

/// Crops the captured high-resolution photo to the detected card region
/// and normalizes orientation & contrast before sending to the OCR backend.
ProcessedCardImage cropAndNormalizeCardImage({
  required Uint8List rawBytes,
  CardCorners? detectedCorners,
}) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) {
    return ProcessedCardImage(
      bytes: rawBytes,
      isValid: false,
      errorMessage: 'Unable to decode captured image.',
    );
  }

  img.Image working = img.bakeOrientation(decoded);

  if (detectedCorners != null) {
    final rect = detectedCorners.boundingRect;
    // Add 3% safety margin so card edges are never clipped
    final padX = rect.width * 0.03;
    final padY = rect.height * 0.03;

    final left = ((rect.left - padX).clamp(0.0, 1.0) * working.width).round();
    final top = ((rect.top - padY).clamp(0.0, 1.0) * working.height).round();
    final right = ((rect.right + padX).clamp(0.0, 1.0) * working.width).round();
    final bottom =
        ((rect.bottom + padY).clamp(0.0, 1.0) * working.height).round();

    final cropW = math.max(1, right - left);
    final cropH = math.max(1, bottom - top);

    if (cropW >= 200 && cropH >= 120) {
      working = img.copyCrop(
        working,
        x: left,
        y: top,
        width: cropW,
        height: cropH,
      );
    }
  }

  if (working.width < 200 || working.height < 120) {
    return ProcessedCardImage(
      bytes: rawBytes,
      isValid: false,
      errorMessage: 'Card is too small in frame. Please move closer.',
    );
  }

  final encoded = Uint8List.fromList(img.encodeJpg(working, quality: 92));
  return ProcessedCardImage(bytes: encoded, isValid: true);
}
