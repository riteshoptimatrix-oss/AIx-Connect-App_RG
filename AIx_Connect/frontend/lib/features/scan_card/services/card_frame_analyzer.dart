import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

enum CardDetectionStatus {
  searching,
  lowLight,
  blurry,
  detected,
  stabilizing,
  readyToCapture,
}

class CardCorners {
  const CardCorners({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });

  final Offset topLeft;
  final Offset topRight;
  final Offset bottomRight;
  final Offset bottomLeft;

  double maxDeltaFrom(CardCorners other) {
    return [
      (topLeft - other.topLeft).distance,
      (topRight - other.topRight).distance,
      (bottomRight - other.bottomRight).distance,
      (bottomLeft - other.bottomLeft).distance,
    ].reduce(math.max);
  }

  Rect get boundingRect {
    final minX = math.min(
      math.min(topLeft.dx, bottomLeft.dx),
      math.min(topRight.dx, bottomRight.dx),
    );
    final maxX = math.max(
      math.max(topLeft.dx, bottomLeft.dx),
      math.max(topRight.dx, bottomRight.dx),
    );
    final minY = math.min(
      math.min(topLeft.dy, topRight.dy),
      math.min(bottomLeft.dy, bottomRight.dy),
    );
    final maxY = math.max(
      math.max(topLeft.dy, topRight.dy),
      math.max(bottomLeft.dy, bottomRight.dy),
    );
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }
}

class FrameAnalysisInput {
  const FrameAnalysisInput({
    required this.lumaBytes,
    required this.width,
    required this.height,
  });

  final Uint8List lumaBytes;
  final int width;
  final int height;
}

class FrameAnalysisResult {
  const FrameAnalysisResult({
    required this.cardDetected,
    required this.isSharp,
    required this.isWellLit,
    required this.sharpnessScore,
    required this.brightness,
    required this.contrast,
    this.corners,
  });

  final bool cardDetected;
  final bool isSharp;
  final bool isWellLit;
  final double sharpnessScore;
  final double brightness;
  final double contrast;
  final CardCorners? corners;
}

/// Pure-Dart computer vision analyzer suitable for isolate execution (`compute`).
FrameAnalysisResult analyzeLumaFrame(FrameAnalysisInput input) {
  const targetW = 160;
  const targetH = 120;
  final srcW = input.width;
  final srcH = input.height;
  final src = input.lumaBytes;

  if (srcW < 32 || srcH < 32 || src.length < srcW * srcH) {
    return const FrameAnalysisResult(
      cardDetected: false,
      isSharp: false,
      isWellLit: false,
      sharpnessScore: 0,
      brightness: 0,
      contrast: 0,
    );
  }

  // Downsample luma to 160x120 for fast, deterministic CV analysis
  final gray = Uint8List(targetW * targetH);
  double sum = 0;
  double sumSq = 0;

  for (int y = 0; y < targetH; y++) {
    final sy = (y * srcH) ~/ targetH;
    final rowOffset = sy * srcW;
    final dstOffset = y * targetW;
    for (int x = 0; x < targetW; x++) {
      final sx = (x * srcW) ~/ targetW;
      final val = src[rowOffset + sx];
      gray[dstOffset + x] = val;
      sum += val;
      sumSq += val * val;
    }
  }

  const totalPixels = targetW * targetH;
  final mean = sum / totalPixels;
  final variance = math.max(0.0, (sumSq / totalPixels) - (mean * mean));
  final contrast = math.sqrt(variance);
  final isWellLit = mean >= 45 && mean <= 235 && contrast >= 18;

  // Compute Laplacian variance in central ROI for sharpness/blur detection
  double lapSum = 0;
  double lapSumSq = 0;
  int lapCount = 0;
  for (int y = 16; y < targetH - 16; y++) {
    for (int x = 16; x < targetW - 16; x++) {
      final idx = y * targetW + x;
      final lap = (-4 * gray[idx] +
              gray[idx - 1] +
              gray[idx + 1] +
              gray[idx - targetW] +
              gray[idx + targetW])
          .toDouble();
      lapSum += lap;
      lapSumSq += lap * lap;
      lapCount++;
    }
  }
  final lapMean = lapCount > 0 ? lapSum / lapCount : 0.0;
  final sharpnessScore =
      lapCount > 0 ? math.max(0.0, (lapSumSq / lapCount) - lapMean * lapMean) : 0.0;
  final isSharp = sharpnessScore >= 45.0;

  // Sobel edge projections to locate rectangular business card boundary
  final rowEnergy = Float64List(targetH);
  final colEnergy = Float64List(targetW);
  int centralEdgePixels = 0;
  const centralArea = (targetH - 32) * (targetW - 32);

  for (int y = 2; y < targetH - 2; y++) {
    for (int x = 2; x < targetW - 2; x++) {
      final idx = y * targetW + x;
      final gx = (gray[idx + 1] - gray[idx - 1]).abs().toDouble();
      final gy = (gray[idx + targetW] - gray[idx - targetW]).abs().toDouble();
      final mag = gx + gy;
      if (mag > 42) {
        rowEnergy[y] += gy;
        colEnergy[x] += gx;
      }
      if (mag > 35 &&
          y >= 16 &&
          y < targetH - 16 &&
          x >= 16 &&
          x < targetW - 16) {
        centralEdgePixels++;
      }
    }
  }

  final top = _findStrongestPeak(rowEnergy, 4, (targetH * 0.42).round());
  final bottom =
      _findStrongestPeak(rowEnergy, (targetH * 0.58).round(), targetH - 5);
  final left = _findStrongestPeak(colEnergy, 4, (targetW * 0.38).round());
  final right =
      _findStrongestPeak(colEnergy, (targetW * 0.62).round(), targetW - 5);

  if (top == null || bottom == null || left == null || right == null) {
    final centralEdgeRatio =
        centralArea > 0 ? centralEdgePixels / centralArea : 0.0;
    final hasCentralCardContent =
        isWellLit && isSharp && centralEdgeRatio >= 0.03;
    return FrameAnalysisResult(
      cardDetected: hasCentralCardContent,
      isSharp: isSharp,
      isWellLit: isWellLit,
      sharpnessScore: sharpnessScore,
      brightness: mean,
      contrast: contrast,
    );
  }

  final cardW = (right - left) / targetW;
  final cardH = (bottom - top) / targetH;
  final areaRatio = cardW * cardH;

  // Pixel aspect ratio check against standard business card proportions (~1.4 to 2.0)
  final pixelW = (right - left).toDouble();
  final pixelH = (bottom - top).toDouble();
  final aspectRatio =
      pixelH > 0 && pixelW > 0 ? math.max(pixelW, pixelH) / math.min(pixelW, pixelH) : 0.0;

  final validGeometry =
      areaRatio >= 0.22 && areaRatio <= 0.90 && aspectRatio >= 1.25 && aspectRatio <= 2.15;

  if (!validGeometry) {
    final centralEdgeRatio =
        centralArea > 0 ? centralEdgePixels / centralArea : 0.0;
    final hasCentralCardContent =
        isWellLit && isSharp && centralEdgeRatio >= 0.03;
    return FrameAnalysisResult(
      cardDetected: hasCentralCardContent,
      isSharp: isSharp,
      isWellLit: isWellLit,
      sharpnessScore: sharpnessScore,
      brightness: mean,
      contrast: contrast,
    );
  }

  final corners = CardCorners(
    topLeft: Offset(left / targetW, top / targetH),
    topRight: Offset(right / targetW, top / targetH),
    bottomRight: Offset(right / targetW, bottom / targetH),
    bottomLeft: Offset(left / targetW, bottom / targetH),
  );

  return FrameAnalysisResult(
    cardDetected: true,
    isSharp: isSharp,
    isWellLit: isWellLit,
    sharpnessScore: sharpnessScore,
    brightness: mean,
    contrast: contrast,
    corners: corners,
  );
}

int? _findStrongestPeak(Float64List energy, int start, int end) {
  if (end <= start) return null;
  double bestVal = 0;
  int bestIdx = -1;
  double total = 0;
  for (int i = start; i <= end; i++) {
    total += energy[i];
    if (energy[i] > bestVal) {
      bestVal = energy[i];
      bestIdx = i;
    }
  }
  final avg = total / (end - start + 1);
  if (bestIdx == -1 || bestVal < math.max(180.0, avg * 1.85)) {
    return null;
  }
  return bestIdx;
}

class CardStabilityTracker {
  CardStabilityTracker({
    this.stabilityThreshold = 3,
    this.maxCornerDelta = 0.08,
    this.autoDetectDuration = const Duration(milliseconds: 650),
  });

  final int stabilityThreshold;
  final double maxCornerDelta;
  final Duration autoDetectDuration;

  CardCorners? _previousCorners;
  DateTime? _detectedSince;
  int _stableCount = 0;
  double _progress = 0.0;

  int get stableCount => _stableCount;
  double get progress => _progress;

  int get remainingSeconds {
    if (_detectedSince == null) {
      return (autoDetectDuration.inMilliseconds / 1000).ceil();
    }
    final remainingMs =
        ((1.0 - _progress) * autoDetectDuration.inMilliseconds).round();
    return (remainingMs / 1000).ceil().clamp(0, 9);
  }

  void reset() {
    _previousCorners = null;
    _detectedSince = null;
    _stableCount = 0;
    _progress = 0.0;
  }

  CardDetectionStatus update(
    FrameAnalysisResult analysis, {
    DateTime? now,
  }) {
    final timestamp = now ?? DateTime.now();

    if (!analysis.isWellLit) {
      reset();
      return CardDetectionStatus.lowLight;
    }
    if (!analysis.cardDetected) {
      reset();
      return CardDetectionStatus.searching;
    }
    if (!analysis.isSharp) {
      _stableCount = math.max(0, _stableCount - 1);
      return CardDetectionStatus.blurry;
    }

    final current = analysis.corners;
    if (current != null && _previousCorners != null) {
      final delta = current.maxDeltaFrom(_previousCorners!);
      _previousCorners = current;
      if (delta > maxCornerDelta * 1.8) {
        _detectedSince = timestamp;
        _stableCount = 1;
        _progress = 0.0;
        return CardDetectionStatus.detected;
      }
    } else {
      _previousCorners = current;
    }

    if (_detectedSince == null) {
      _detectedSince = timestamp;
      _stableCount = 1;
      _progress = 0.0;
      return CardDetectionStatus.detected;
    }

    _stableCount = math.min(stabilityThreshold, _stableCount + 1);
    final elapsedMs = timestamp.difference(_detectedSince!).inMilliseconds;
    final totalMs = math.max(1, autoDetectDuration.inMilliseconds);
    _progress = (elapsedMs / totalMs).clamp(0.0, 1.0);

    if (elapsedMs >= totalMs) {
      _progress = 1.0;
      return CardDetectionStatus.readyToCapture;
    }
    return CardDetectionStatus.stabilizing;
  }
}
