import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

class CardBlurCheckResult {
  const CardBlurCheckResult({
    required this.isBlurry,
    required this.sharpnessScore,
    required this.peakTileSharpness,
    this.reason,
  });

  final bool isBlurry;
  final double sharpnessScore;
  final double peakTileSharpness;
  final String? reason;
}

/// Runs [assessCardImageClarity] in a background isolate so the UI stays smooth.
Future<CardBlurCheckResult> assessCardImageClarityAsync(Uint8List imageBytes) {
  return compute(assessCardImageClarity, imageBytes);
}

/// Evaluates whether a scanned/captured business card image is too blurry or
/// lacks sufficient edge clarity to read reliably.
CardBlurCheckResult assessCardImageClarity(Uint8List imageBytes) {
  if (imageBytes.isEmpty) {
    return const CardBlurCheckResult(
      isBlurry: true,
      sharpnessScore: 0,
      peakTileSharpness: 0,
      reason: 'empty_image',
    );
  }

  final decoded = img.decodeImage(imageBytes);
  if (decoded == null) {
    return const CardBlurCheckResult(
      isBlurry: false,
      sharpnessScore: 0,
      peakTileSharpness: 0,
      reason: 'undecodable',
    );
  }

  final working = img.bakeOrientation(decoded);
  if (working.width < 160 || working.height < 100) {
    return const CardBlurCheckResult(
      isBlurry: true,
      sharpnessScore: 0,
      peakTileSharpness: 0,
      reason: 'low_resolution',
    );
  }

  // Keep resolution up to 720px wide so out-of-focus blur is not masked by
  // aggressive downscaling, while capping huge photos for fast evaluation.
  const maxAnalysisW = 720;
  final int targetW;
  final int targetH;
  if (working.width > maxAnalysisW) {
    targetW = maxAnalysisW;
    targetH = (maxAnalysisW * working.height / working.width)
        .round()
        .clamp(120, 960);
  } else {
    targetW = working.width;
    targetH = working.height;
  }
  final resized = (working.width == targetW && working.height == targetH)
      ? working
      : img.copyResize(
          working,
          width: targetW,
          height: targetH,
          interpolation: img.Interpolation.linear,
        );

  final gray = Uint8List(targetW * targetH);
  for (int y = 0; y < targetH; y++) {
    final rowOffset = y * targetW;
    for (int x = 0; x < targetW; x++) {
      final p = resized.getPixel(x, y);
      final luma = (0.299 * p.r + 0.587 * p.g + 0.114 * p.b).round();
      gray[rowOffset + x] = luma.clamp(0, 255);
    }
  }

  final x0 = (targetW * 0.08).round().clamp(1, targetW - 2);
  final x1 = (targetW - x0).clamp(x0 + 2, targetW - 1);
  final y0 = (targetH * 0.08).round().clamp(1, targetH - 2);
  final y1 = (targetH - y0).clamp(y0 + 2, targetH - 1);

  final globalSharpness = _laplacianVariance(gray, targetW, x0, y0, x1, y1);

  // Evaluate 4x4 interior tiles so minimalist cards with large blank margins
  // still pass when their text/logo regions are crisp, while out-of-focus
  // photos fail across all tiles.
  const gridCols = 4;
  const gridRows = 4;
  final tileW = (x1 - x0) ~/ gridCols;
  final tileH = (y1 - y0) ~/ gridRows;
  final tileScores = <double>[];

  if (tileW >= 8 && tileH >= 8) {
    for (int gy = 0; gy < gridRows; gy++) {
      final ty0 = y0 + gy * tileH;
      final ty1 = gy == gridRows - 1 ? y1 : ty0 + tileH;
      for (int gx = 0; gx < gridCols; gx++) {
        final tx0 = x0 + gx * tileW;
        final tx1 = gx == gridCols - 1 ? x1 : tx0 + tileW;
        tileScores.add(_laplacianVariance(gray, targetW, tx0, ty0, tx1, ty1));
      }
    }
  } else {
    tileScores.add(globalSharpness);
  }

  tileScores.sort((a, b) => b.compareTo(a));
  final topCount = math.min(4, tileScores.length);
  final peakTileSharpness =
      tileScores.take(topCount).reduce((a, b) => a + b) / topCount;

  final isBlurry = peakTileSharpness < 55.0 ||
      (globalSharpness < 42.0 && peakTileSharpness < 110.0);

  return CardBlurCheckResult(
    isBlurry: isBlurry,
    sharpnessScore: globalSharpness,
    peakTileSharpness: peakTileSharpness,
    reason: isBlurry ? 'blurry' : null,
  );
}

double _laplacianVariance(
  Uint8List gray,
  int stride,
  int x0,
  int y0,
  int x1,
  int y1,
) {
  if (x1 <= x0 || y1 <= y0) return 0;

  double sum = 0;
  double sumSq = 0;
  int count = 0;

  for (int y = y0; y < y1; y++) {
    final row = y * stride;
    for (int x = x0; x < x1; x++) {
      final idx = row + x;
      final lap = (-4 * gray[idx] +
              gray[idx - 1] +
              gray[idx + 1] +
              gray[idx - stride] +
              gray[idx + stride])
          .toDouble();
      sum += lap;
      sumSq += lap * lap;
      count++;
    }
  }

  if (count == 0) return 0;
  final mean = sum / count;
  return math.max(0.0, (sumSq / count) - (mean * mean));
}
