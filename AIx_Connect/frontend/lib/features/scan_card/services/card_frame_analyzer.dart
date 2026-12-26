import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:image/image.dart' as img;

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

  /// Orders any 4 corner points deterministically into (TL, TR, BR, BL).
  factory CardCorners.ordered(List<Offset> points) {
    assert(points.length == 4);
    final sortedBySum = List<Offset>.from(points)
      ..sort((a, b) => (a.dx + a.dy).compareTo(b.dx + b.dy));
    final tl = sortedBySum.first;
    final br = sortedBySum.last;
    final remaining = [sortedBySum[1], sortedBySum[2]];
    remaining.sort((a, b) => (a.dy - a.dx).compareTo(b.dy - b.dx));
    final tr = remaining.first;
    final bl = remaining.last;
    return CardCorners(
      topLeft: tl,
      topRight: tr,
      bottomRight: br,
      bottomLeft: bl,
    );
  }

  final Offset topLeft;
  final Offset topRight;
  final Offset bottomRight;
  final Offset bottomLeft;

  List<Offset> get asList => [topLeft, topRight, bottomRight, bottomLeft];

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

  /// Polygon area in normalized [0..1]^2 coordinates via Shoelace formula.
  double get area {
    final pts = asList;
    double sum = 0;
    for (int i = 0; i < 4; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % 4];
      sum += (a.dx * b.dy) - (b.dx * a.dy);
    }
    return sum.abs() * 0.5;
  }

  /// Verifies the quadrilateral is strictly convex with consistent winding.
  bool get isConvex {
    final pts = asList;
    double? sign;
    for (int i = 0; i < 4; i++) {
      final p0 = pts[i];
      final p1 = pts[(i + 1) % 4];
      final p2 = pts[(i + 2) % 4];
      final cross =
          (p1.dx - p0.dx) * (p2.dy - p1.dy) - (p1.dy - p0.dy) * (p2.dx - p1.dx);
      if (cross.abs() < 1e-6) return false;
      if (sign == null) {
        sign = cross;
      } else if (sign * cross <= 0) {
        return false;
      }
    }
    return true;
  }

  /// Estimates pixel aspect ratio (longer side / shorter side) for an image.
  double aspectRatioForSize(int width, int height) {
    final tlPx = Offset(topLeft.dx * width, topLeft.dy * height);
    final trPx = Offset(topRight.dx * width, topRight.dy * height);
    final brPx = Offset(bottomRight.dx * width, bottomRight.dy * height);
    final blPx = Offset(bottomLeft.dx * width, bottomLeft.dy * height);

    final avgW = ((trPx - tlPx).distance + (brPx - blPx).distance) * 0.5;
    final avgH = ((blPx - tlPx).distance + (brPx - trPx).distance) * 0.5;
    if (avgW <= 1 || avgH <= 1) return 0.0;
    return math.max(avgW, avgH) / math.min(avgW, avgH);
  }

  /// Checks opposite-edge length ratio to reject heavily distorted shapes.
  double perspectiveSkewForSize(int width, int height) {
    final tlPx = Offset(topLeft.dx * width, topLeft.dy * height);
    final trPx = Offset(topRight.dx * width, topRight.dy * height);
    final brPx = Offset(bottomRight.dx * width, bottomRight.dy * height);
    final blPx = Offset(bottomLeft.dx * width, bottomLeft.dy * height);

    final wTop = (trPx - tlPx).distance;
    final wBot = (brPx - blPx).distance;
    final hLeft = (blPx - tlPx).distance;
    final hRight = (brPx - trPx).distance;

    if (math.min(wTop, wBot) < 4 || math.min(hLeft, hRight) < 4) return 99.0;
    final wRatio = math.max(wTop, wBot) / math.min(wTop, wBot);
    final hRatio = math.max(hLeft, hRight) / math.min(hLeft, hRight);
    return math.max(wRatio, hRatio);
  }

  /// Verifies all 4 interior corner angles lie within a realistic perspective range.
  bool hasValidCornerAngles(int width, int height) {
    final pts = asList
        .map((p) => Offset(p.dx * width, p.dy * height))
        .toList(growable: false);
    for (int i = 0; i < 4; i++) {
      final prev = pts[(i + 3) % 4];
      final curr = pts[i];
      final next = pts[(i + 1) % 4];
      final v1 = prev - curr;
      final v2 = next - curr;
      final len1 = v1.distance;
      final len2 = v2.distance;
      if (len1 < 8 || len2 < 8) return false;
      final cosAngle = ((v1.dx * v2.dx) + (v1.dy * v2.dy)) / (len1 * len2);
      if (cosAngle.abs() > 0.52) {
        // Outside ~[58 deg, 122 deg]
        return false;
      }
    }
    return true;
  }

  CardCorners clampToUnit() {
    Offset clampPt(Offset p) =>
        Offset(p.dx.clamp(0.0, 1.0), p.dy.clamp(0.0, 1.0));
    return CardCorners(
      topLeft: clampPt(topLeft),
      topRight: clampPt(topRight),
      bottomRight: clampPt(bottomRight),
      bottomLeft: clampPt(bottomLeft),
    );
  }
}

class FrameAnalysisInput {
  const FrameAnalysisInput({
    required this.lumaBytes,
    required this.width,
    required this.height,
    this.bytesPerRow,
    this.rotationDegrees = 0,
  });

  final Uint8List lumaBytes;
  final int width;
  final int height;
  final int? bytesPerRow;

  /// Clockwise rotation in degrees (0, 90, 180, 270) needed to align the
  /// raw camera sensor buffer with the upright display preview.
  final int rotationDegrees;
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

/// Fast pure-Dart CV analyzer for live camera luma frames (runs in isolate).
FrameAnalysisResult analyzeLumaFrame(FrameAnalysisInput input) {
  final srcW = input.width;
  final srcH = input.height;
  final stride = input.bytesPerRow ?? srcW;
  final src = input.lumaBytes;

  if (srcW < 32 ||
      srcH < 32 ||
      stride < srcW ||
      src.length < stride * (srcH - 1) + srcW) {
    return const FrameAnalysisResult(
      cardDetected: false,
      isSharp: false,
      isWellLit: false,
      sharpnessScore: 0,
      brightness: 0,
      contrast: 0,
    );
  }

  final rot = ((input.rotationDegrees % 360) + 360) % 360;
  final swapAxes = rot == 90 || rot == 270;
  final dispW = swapAxes ? srcH : srcW;
  final dispH = swapAxes ? srcW : srcH;

  final int targetW;
  final int targetH;
  if (dispW >= dispH) {
    targetW = 160;
    targetH = (160 * dispH / dispW).round().clamp(80, 160);
  } else {
    targetH = 160;
    targetW = (160 * dispW / dispH).round().clamp(80, 160);
  }

  final gray = Uint8List(targetW * targetH);
  double sum = 0;
  double sumSq = 0;

  for (int y = 0; y < targetH; y++) {
    final dstOffset = y * targetW;
    for (int x = 0; x < targetW; x++) {
      final int sx;
      final int sy;
      if (rot == 90) {
        // 90 CW: display (x, y) comes from sensor (y, srcH - 1 - x)
        sx = (y * srcW) ~/ targetH;
        sy = srcH - 1 - ((x * srcH) ~/ targetW);
      } else if (rot == 270) {
        // 270 CW: display (x, y) comes from sensor (srcW - 1 - y, x)
        sx = srcW - 1 - ((y * srcW) ~/ targetH);
        sy = (x * srcH) ~/ targetW;
      } else if (rot == 180) {
        sx = srcW - 1 - ((x * srcW) ~/ targetW);
        sy = srcH - 1 - ((y * srcH) ~/ targetH);
      } else {
        sx = (x * srcW) ~/ targetW;
        sy = (y * srcH) ~/ targetH;
      }
      final val = src[sy.clamp(0, srcH - 1) * stride + sx.clamp(0, srcW - 1)];
      gray[dstOffset + x] = val;
      sum += val;
      sumSq += val * val;
    }
  }

  final totalPixels = targetW * targetH;
  final mean = sum / totalPixels;
  final variance = math.max(0.0, (sumSq / totalPixels) - (mean * mean));
  final contrast = math.sqrt(variance);
  final isWellLit = mean >= 40 && mean <= 240 && contrast >= 16;

  final sharpnessScore = _computeSharpness(gray, targetW, targetH);
  final isSharp = sharpnessScore >= 40.0;

  final detectedCorners = _detectQuadFromMaps(
    luma: gray,
    borderDist: null,
    w: targetW,
    h: targetH,
    fastMode: true,
  );

  // Primary: 4 corners locked cleanly inside frame.
  // Fallback for white-on-white cards: crisp text/detail concentrated inside the
  // centered guide region while outer top/bottom strips are calmer.
  final isFullyInsideFrame = detectedCorners != null &&
      detectedCorners.boundingRect.left >= 0.015 &&
      detectedCorners.boundingRect.right <= 0.985 &&
      detectedCorners.boundingRect.top >= 0.015 &&
      detectedCorners.boundingRect.bottom <= 0.985;

  if (isFullyInsideFrame) {
    return FrameAnalysisResult(
      cardDetected: true,
      isSharp: isSharp,
      isWellLit: isWellLit,
      sharpnessScore: sharpnessScore,
      brightness: mean,
      contrast: contrast,
      corners: detectedCorners,
    );
  }

  final hasCenteredCardContent =
      isWellLit && isSharp && _hasCenteredCardDetail(gray, targetW, targetH);

  return FrameAnalysisResult(
    cardDetected: hasCenteredCardContent,
    isSharp: isSharp,
    isWellLit: isWellLit,
    sharpnessScore: sharpnessScore,
    brightness: mean,
    contrast: contrast,
  );
}

bool _hasCenteredCardDetail(Uint8List gray, int w, int h) {
  final x0 = (w * 0.10).round();
  final x1 = (w * 0.90).round();
  final y0 = (h * 0.24).round();
  final y1 = (h * 0.76).round();
  if (x1 <= x0 + 4 || y1 <= y0 + 4) return false;

  int centerEdges = 0;
  final centerArea = (x1 - x0) * (y1 - y0);
  for (int y = y0; y < y1; y++) {
    final row = y * w;
    for (int x = x0; x < x1; x++) {
      final idx = row + x;
      final gx = (gray[idx + 1] - gray[idx - 1]).abs();
      final gy = (gray[idx + w] - gray[idx - w]).abs();
      if (gx + gy > 34) centerEdges++;
    }
  }
  final centerRatio = centerArea > 0 ? centerEdges / centerArea : 0.0;
  return centerRatio >= 0.036;
}

/// High-accuracy 4-corner card boundary detector for captured photos & gallery images.
CardCorners? detectCardCornersFromImage(img.Image bakedImage) {
  final srcW = bakedImage.width;
  final srcH = bakedImage.height;
  if (srcW < 64 || srcH < 64) return null;

  const maxDim = 320;
  final int workW;
  final int workH;
  if (srcW >= srcH) {
    workW = maxDim;
    workH = (maxDim * srcH / srcW).round().clamp(120, maxDim);
  } else {
    workH = maxDim;
    workW = (maxDim * srcW / srcH).round().clamp(120, maxDim);
  }

  final resized = img.copyResize(
    bakedImage,
    width: workW,
    height: workH,
    interpolation: img.Interpolation.average,
  );

  final n = workW * workH;
  final rArr = Uint8List(n);
  final gArr = Uint8List(n);
  final bArr = Uint8List(n);
  final luma = Uint8List(n);

  for (int y = 0; y < workH; y++) {
    final rowOffset = y * workW;
    for (int x = 0; x < workW; x++) {
      final px = resized.getPixel(x, y);
      final r = px.r.toInt().clamp(0, 255);
      final g = px.g.toInt().clamp(0, 255);
      final b = px.b.toInt().clamp(0, 255);
      final idx = rowOffset + x;
      rArr[idx] = r;
      gArr[idx] = g;
      bArr[idx] = b;
      luma[idx] = ((299 * r + 587 * g + 114 * b) ~/ 1000).clamp(0, 255);
    }
  }

  final borderDist = _computeBorderColorDistance(rArr, gArr, bArr, workW, workH);

  return _detectQuadFromMaps(
    luma: luma,
    borderDist: borderDist,
    w: workW,
    h: workH,
    fastMode: false,
  );
}

Uint8List _computeBorderColorDistance(
  Uint8List rArr,
  Uint8List gArr,
  Uint8List bArr,
  int w,
  int h,
) {
  final padX = math.max(2, (w * 0.03).round());
  final padY = math.max(2, (h * 0.03).round());

  List<int> medianRgb(int x0, int y0, int x1, int y1) {
    final rs = <int>[];
    final gs = <int>[];
    final bs = <int>[];
    for (int y = y0; y < y1; y++) {
      for (int x = x0; x < x1; x++) {
        final idx = y * w + x;
        rs.add(rArr[idx]);
        gs.add(gArr[idx]);
        bs.add(bArr[idx]);
      }
    }
    if (rs.isEmpty) return [128, 128, 128];
    rs.sort();
    gs.sort();
    bs.sort();
    final mid = rs.length ~/ 2;
    return [rs[mid], gs[mid], bs[mid]];
  }

  final strips = <List<int>>[
    medianRgb(0, 0, w, padY), // top
    medianRgb(0, h - padY, w, h), // bottom
    medianRgb(0, 0, padX, h), // left
    medianRgb(w - padX, 0, w, h), // right
  ];

  final distMap = Uint8List(w * h);
  for (int i = 0; i < w * h; i++) {
    final r = rArr[i];
    final g = gArr[i];
    final b = bArr[i];
    double minDist = 1e9;
    for (final s in strips) {
      final dr = (r - s[0]).toDouble();
      final dg = (g - s[1]).toDouble();
      final db = (b - s[2]).toDouble();
      final d = math.sqrt(dr * dr + dg * dg + db * db);
      if (d < minDist) minDist = d;
    }
    distMap[i] = minDist.clamp(0.0, 255.0).round();
  }
  return distMap;
}

double _computeSharpness(Uint8List gray, int w, int h) {
  final x0 = (w * 0.12).round();
  final x1 = w - x0;
  final y0 = (h * 0.12).round();
  final y1 = h - y0;
  if (x1 <= x0 + 2 || y1 <= y0 + 2) return 0;

  double lapSum = 0;
  double lapSumSq = 0;
  int lapCount = 0;
  for (int y = y0; y < y1; y++) {
    final row = y * w;
    for (int x = x0; x < x1; x++) {
      final idx = row + x;
      final lap = (-4 * gray[idx] +
              gray[idx - 1] +
              gray[idx + 1] +
              gray[idx - w] +
              gray[idx + w])
          .toDouble();
      lapSum += lap;
      lapSumSq += lap * lap;
      lapCount++;
    }
  }
  if (lapCount == 0) return 0;
  final lapMean = lapSum / lapCount;
  return math.max(0.0, (lapSumSq / lapCount) - lapMean * lapMean);
}

Uint8List _gaussianBlur3x3(Uint8List src, int w, int h) {
  final dst = Uint8List.fromList(src);
  for (int y = 1; y < h - 1; y++) {
    final row = y * w;
    for (int x = 1; x < w - 1; x++) {
      final idx = row + x;
      final val = (src[idx - w - 1] +
              2 * src[idx - w] +
              src[idx - w + 1] +
              2 * src[idx - 1] +
              4 * src[idx] +
              2 * src[idx + 1] +
              src[idx + w - 1] +
              2 * src[idx + w] +
              src[idx + w + 1]) >>
          4;
      dst[idx] = val;
    }
  }
  return dst;
}

/// Fast separable box blur with radius [r] used to estimate uneven background lighting.
Uint8List _boxBlur(Uint8List src, int w, int h, int r) {
  final tmp = Float32List(w * h);
  final dst = Uint8List(w * h);

  // Horizontal pass
  for (int y = 0; y < h; y++) {
    final row = y * w;
    double sum = 0;
    int count = 0;
    for (int x = 0; x <= math.min(r, w - 1); x++) {
      sum += src[row + x];
      count++;
    }
    for (int x = 0; x < w; x++) {
      tmp[row + x] = sum / count;
      final removeX = x - r;
      if (removeX >= 0) {
        sum -= src[row + removeX];
        count--;
      }
      final addX = x + r + 1;
      if (addX < w) {
        sum += src[row + addX];
        count++;
      }
    }
  }

  // Vertical pass
  for (int x = 0; x < w; x++) {
    double sum = 0;
    int count = 0;
    for (int y = 0; y <= math.min(r, h - 1); y++) {
      sum += tmp[y * w + x];
      count++;
    }
    for (int y = 0; y < h; y++) {
      dst[y * w + x] = (sum / count).round().clamp(0, 255);
      final removeY = y - r;
      if (removeY >= 0) {
        sum -= tmp[removeY * w + x];
        count--;
      }
      final addY = y + r + 1;
      if (addY < h) {
        sum += tmp[addY * w + x];
        count++;
      }
    }
  }

  return dst;
}

/// Removes slow illumination gradients so uneven wall/desk lighting cannot
/// create full-height fake threshold regions.
Uint8List _normalizeIllumination(Uint8List luma, int w, int h) {
  final radius = math.max(12, (math.min(w, h) * 0.14).round());
  final bg = _boxBlur(luma, w, h, radius);
  final out = Uint8List(w * h);
  for (int i = 0; i < w * h; i++) {
    out[i] = (luma[i] - bg[i] + 128).clamp(0, 255);
  }
  return out;
}

class _GradientField {
  _GradientField(this.gx, this.gy, this.mag);
  final Float32List gx;
  final Float32List gy;
  final Float32List mag;
}

_GradientField _computeGradients(
  Uint8List smoothLuma,
  Uint8List? smoothBorderDist,
  int w,
  int h,
) {
  final n = w * h;
  final gx = Float32List(n);
  final gy = Float32List(n);
  final mag = Float32List(n);

  for (int y = 1; y < h - 1; y++) {
    final row = y * w;
    for (int x = 1; x < w - 1; x++) {
      final i = row + x;
      final lgx = (-smoothLuma[i - w - 1] +
              smoothLuma[i - w + 1] -
              2 * smoothLuma[i - 1] +
              2 * smoothLuma[i + 1] -
              smoothLuma[i + w - 1] +
              smoothLuma[i + w + 1])
          .toDouble();
      final lgy = (-smoothLuma[i - w - 1] -
              2 * smoothLuma[i - w] -
              smoothLuma[i - w + 1] +
              smoothLuma[i + w - 1] +
              2 * smoothLuma[i + w] +
              smoothLuma[i + w + 1])
          .toDouble();
      double lmag = math.sqrt(lgx * lgx + lgy * lgy) * 0.25;

      double fx = lgx * 0.25;
      double fy = lgy * 0.25;

      if (smoothBorderDist != null) {
        final bgx = (-smoothBorderDist[i - w - 1] +
                smoothBorderDist[i - w + 1] -
                2 * smoothBorderDist[i - 1] +
                2 * smoothBorderDist[i + 1] -
                smoothBorderDist[i + w - 1] +
                smoothBorderDist[i + w + 1]) *
            0.25;
        final bgy = (-smoothBorderDist[i - w - 1] -
                2 * smoothBorderDist[i - w] -
                smoothBorderDist[i - w + 1] +
                smoothBorderDist[i + w - 1] +
                2 * smoothBorderDist[i + w] +
                smoothBorderDist[i + w + 1]) *
            0.25;
        final bmag = math.sqrt(bgx * bgx + bgy * bgy);
        if (bmag > lmag) {
          lmag = bmag;
          fx = bgx;
          fy = bgy;
        }
      }

      gx[i] = fx;
      gy[i] = fy;
      mag[i] = lmag;
    }
  }
  return _GradientField(gx, gy, mag);
}

CardCorners? _detectQuadFromMaps({
  required Uint8List luma,
  required Uint8List? borderDist,
  required int w,
  required int h,
  required bool fastMode,
}) {
  final smoothLuma = _gaussianBlur3x3(luma, w, h);
  final smoothBorder =
      borderDist != null ? _gaussianBlur3x3(borderDist, w, h) : null;
  final grad = _computeGradients(smoothLuma, smoothBorder, w, h);

  final candidates = <CardCorners>[];

  // Strategy 1: Border-color distance foreground mask
  if (smoothBorder != null) {
    final borderThresh = math.max(20, _otsuThreshold(smoothBorder));
    _addMaskCandidates(
      candidates: candidates,
      map: smoothBorder,
      thresh: borderThresh,
      above: true,
      w: w,
      h: h,
      grad: grad,
    );
  }

  // Strategy 2: Illumination-normalized luminance masks (blocks wall-shadow gradient strips!)
  final normLuma = _normalizeIllumination(smoothLuma, w, h);
  _addMaskCandidates(
    candidates: candidates,
    map: normLuma,
    thresh: 136,
    above: true,
    w: w,
    h: h,
    grad: grad,
  );
  _addMaskCandidates(
    candidates: candidates,
    map: normLuma,
    thresh: 120,
    above: false,
    w: w,
    h: h,
    grad: grad,
  );

  // Strategy 3: Global Otsu luminance masks (strong for clear light/dark contrast)
  final lumaOtsu = _otsuThreshold(smoothLuma);
  _addMaskCandidates(
    candidates: candidates,
    map: smoothLuma,
    thresh: lumaOtsu,
    above: true,
    w: w,
    h: h,
    grad: grad,
  );
  _addMaskCandidates(
    candidates: candidates,
    map: smoothLuma,
    thresh: lumaOtsu,
    above: false,
    w: w,
    h: h,
    grad: grad,
  );

  // Strategy 4: Dominant-orientation rotated edge projections + line refinement
  final angles = _dominantCardAngles(grad, w, h, maxAngles: fastMode ? 2 : 3);
  for (final theta in angles) {
    final quad = _findQuadAtOrientation(grad, w, h, theta);
    if (quad != null) {
      candidates.add(quad);
      final refined = _refineQuadWithEdgeLines(quad, grad, w, h);
      if (refined != null) candidates.add(refined);
    }
  }

  if (candidates.isEmpty) return null;

  CardCorners? best;
  double bestScore = -1e9;
  for (final rawQuad in candidates) {
    final quad = rawQuad.clampToUnit();
    if (!_isValidCardQuad(quad, w, h)) continue;
    final score = _scoreQuad(quad, smoothLuma, smoothBorder, grad, w, h);
    if (score > bestScore) {
      bestScore = score;
      best = quad;
    }
  }

  if (best == null || bestScore < (fastMode ? 18.0 : 22.0)) {
    return null;
  }
  return best;
}

int _otsuThreshold(Uint8List data) {
  final hist = Int32List(256);
  for (int i = 0; i < data.length; i++) {
    hist[data[i]]++;
  }
  final total = data.length;
  double sum = 0;
  for (int i = 0; i < 256; i++) {
    sum += i * hist[i];
  }
  double sumB = 0;
  int wB = 0;
  double varMax = 0;
  int threshold = 128;
  for (int t = 0; t < 256; t++) {
    wB += hist[t];
    if (wB == 0) continue;
    final wF = total - wB;
    if (wF == 0) break;
    sumB += t * hist[t];
    final mB = sumB / wB;
    final mF = (sum - sumB) / wF;
    final varBetween = wB.toDouble() * wF.toDouble() * (mB - mF) * (mB - mF);
    if (varBetween > varMax) {
      varMax = varBetween;
      threshold = t;
    }
  }
  return threshold;
}

void _addMaskCandidates({
  required List<CardCorners> candidates,
  required Uint8List map,
  required int thresh,
  required bool above,
  required int w,
  required int h,
  required _GradientField grad,
}) {
  final n = w * h;
  final mask = Uint8List(n);
  for (int i = 0; i < n; i++) {
    final fg = above ? (map[i] >= thresh) : (map[i] <= thresh);
    if (fg) mask[i] = 1;
  }

  final visited = Uint8List(n);
  final queue = Int32List(n);
  final minArea = (n * 0.14).round();
  final maxArea = (n * 0.92).round();

  List<Offset>? bestPts;
  int bestScore = 0;

  final x0 = (w * 0.18).round();
  final x1 = (w * 0.82).round();
  final y0 = (h * 0.18).round();
  final y1 = (h * 0.82).round();

  for (int sy = y0; sy < y1; sy += 3) {
    for (int sx = x0; sx < x1; sx += 3) {
      final startIdx = sy * w + sx;
      if (mask[startIdx] == 0 || visited[startIdx] == 1) continue;

      int head = 0;
      int tail = 0;
      queue[tail++] = startIdx;
      visited[startIdx] = 1;
      int borderTouches = 0;
      int minPx = w, maxPx = 0, minPy = h, maxPy = 0;
      final boundaryPts = <Offset>[];

      while (head < tail) {
        final idx = queue[head++];
        final px = idx % w;
        final py = idx ~/ w;
        if (px < minPx) minPx = px;
        if (px > maxPx) maxPx = px;
        if (py < minPy) minPy = py;
        if (py > maxPy) maxPy = py;

        if (px <= 1 || px >= w - 2 || py <= 1 || py >= h - 2) {
          borderTouches++;
        }
        bool isBoundary = false;
        if (px > 0) {
          final nb = idx - 1;
          if (mask[nb] == 0) {
            isBoundary = true;
          } else if (visited[nb] == 0) {
            visited[nb] = 1;
            queue[tail++] = nb;
          }
        }
        if (px < w - 1) {
          final nb = idx + 1;
          if (mask[nb] == 0) {
            isBoundary = true;
          } else if (visited[nb] == 0) {
            visited[nb] = 1;
            queue[tail++] = nb;
          }
        }
        if (py > 0) {
          final nb = idx - w;
          if (mask[nb] == 0) {
            isBoundary = true;
          } else if (visited[nb] == 0) {
            visited[nb] = 1;
            queue[tail++] = nb;
          }
        }
        if (py < h - 1) {
          final nb = idx + w;
          if (mask[nb] == 0) {
            isBoundary = true;
          } else if (visited[nb] == 0) {
            visited[nb] = 1;
            queue[tail++] = nb;
          }
        }
        if (isBoundary) {
          boundaryPts.add(Offset(px.toDouble(), py.toDouble()));
        }
      }

      if (tail >= minArea && tail <= maxArea && boundaryPts.length >= 16) {
        // Reject strips that span completely from top-to-bottom or left-to-right image borders
        final spansFullHeight = minPy <= 1 && maxPy >= h - 2;
        final spansFullWidth = minPx <= 1 && maxPx >= w - 2;
        if (spansFullHeight || spansFullWidth) continue;

        final perimeterRatio = borderTouches / (2.0 * (w + h));
        if (perimeterRatio < 0.50 && tail > bestScore) {
          bestScore = tail;
          bestPts = boundaryPts;
        }
      }
    }
  }

  if (bestPts == null) return;
  final hull = _convexHull(bestPts);
  if (hull.length < 4) return;

  final rect = _minAreaRectFromHull(hull, w, h);
  if (rect != null) {
    candidates.add(rect);
    final refined = _refineQuadWithEdgeLines(rect, grad, w, h);
    if (refined != null) {
      candidates.add(refined);
    }
  }
}

List<Offset> _convexHull(List<Offset> points) {
  if (points.length <= 3) return points;
  final pts = List<Offset>.from(points)
    ..sort((a, b) {
      final cmp = a.dx.compareTo(b.dx);
      return cmp != 0 ? cmp : a.dy.compareTo(b.dy);
    });

  double cross(Offset o, Offset a, Offset b) =>
      (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);

  final lower = <Offset>[];
  for (final p in pts) {
    while (lower.length >= 2 &&
        cross(lower[lower.length - 2], lower.last, p) <= 0) {
      lower.removeLast();
    }
    lower.add(p);
  }

  final upper = <Offset>[];
  for (int i = pts.length - 1; i >= 0; i--) {
    final p = pts[i];
    while (upper.length >= 2 &&
        cross(upper[upper.length - 2], upper.last, p) <= 0) {
      upper.removeLast();
    }
    upper.add(p);
  }

  lower.removeLast();
  upper.removeLast();
  return [...lower, ...upper];
}

CardCorners? _minAreaRectFromHull(List<Offset> hull, int w, int h) {
  if (hull.length < 3) return null;
  double minArea = double.infinity;
  List<Offset>? bestCorners;

  for (int i = 0; i < hull.length; i++) {
    final p1 = hull[i];
    final p2 = hull[(i + 1) % hull.length];
    final edge = p2 - p1;
    final len = edge.distance;
    if (len < 1e-3) continue;
    final ux = edge.dx / len;
    final uy = edge.dy / len;
    final vx = -uy;
    final vy = ux;

    double minU = double.infinity;
    double maxU = -double.infinity;
    double minV = double.infinity;
    double maxV = -double.infinity;

    for (final p in hull) {
      final u = p.dx * ux + p.dy * uy;
      final v = p.dx * vx + p.dy * vy;
      if (u < minU) minU = u;
      if (u > maxU) maxU = u;
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }

    final area = (maxU - minU) * (maxV - minV);
    if (area < minArea) {
      minArea = area;
      Offset toWorld(double u, double v) => Offset(
            (u * ux + v * vx) / w,
            (u * uy + v * vy) / h,
          );
      bestCorners = [
        toWorld(minU, minV),
        toWorld(maxU, minV),
        toWorld(maxU, maxV),
        toWorld(minU, maxV),
      ];
    }
  }

  if (bestCorners == null) return null;
  return CardCorners.ordered(bestCorners);
}

List<double> _dominantCardAngles(_GradientField grad, int w, int h,
    {int maxAngles = 3}) {
  final bins = Float64List(90);
  for (int y = 2; y < h - 2; y++) {
    final row = y * w;
    for (int x = 2; x < w - 2; x++) {
      final i = row + x;
      final m = grad.mag[i];
      if (m < 14.0) continue;
      double deg = math.atan2(grad.gy[i], grad.gx[i]) * 180.0 / math.pi;
      deg = ((deg % 90.0) + 90.0) % 90.0;
      final bin = deg.floor().clamp(0, 89);
      bins[bin] += m;
    }
  }

  final results = <double>[0.0];
  final indexed = List<int>.generate(90, (i) => i)
    ..sort((a, b) => bins[b].compareTo(bins[a]));
  for (final b in indexed) {
    if (results.length >= maxAngles) break;
    final deg = b > 45 ? (b - 90).toDouble() : b.toDouble();
    final rad = deg * math.pi / 180.0;
    final tooClose =
        results.any((r) => (r - rad).abs() < 4.0 * math.pi / 180.0);
    if (!tooClose && bins[b] > 0) {
      results.add(rad);
    }
  }
  return results;
}

CardCorners? _findQuadAtOrientation(
  _GradientField grad,
  int w,
  int h,
  double theta,
) {
  final cosT = math.cos(theta);
  final sinT = math.sin(theta);
  final cx = w * 0.5;
  final cy = h * 0.5;

  final halfDiag = (0.5 * math.sqrt(w * w + h * h)).ceil() + 2;
  final lenU = halfDiag * 2 + 1;
  final lenV = halfDiag * 2 + 1;
  final uEnergy = Float64List(lenU);
  final vEnergy = Float64List(lenV);

  for (int y = 2; y < h - 2; y++) {
    final row = y * w;
    final dy = y - cy;
    for (int x = 2; x < w - 2; x++) {
      final i = row + x;
      final m = grad.mag[i];
      if (m < 14.0) continue;
      final dx = x - cx;
      final u = (dx * cosT + dy * sinT + halfDiag).round();
      final v = (-dx * sinT + dy * cosT + halfDiag).round();
      if (u < 0 || u >= lenU || v < 0 || v >= lenV) continue;

      final gu = (grad.gx[i] * cosT + grad.gy[i] * sinT).abs();
      final gv = (-grad.gx[i] * sinT + grad.gy[i] * cosT).abs();
      if (gu > gv * 1.15) {
        uEnergy[u] += gu;
      }
      if (gv > gu * 1.15) {
        vEnergy[v] += gv;
      }
    }
  }

  final leftCandidates = _findBoundaryPeaks(
    uEnergy,
    2,
    (halfDiag - w * 0.08).round().clamp(3, lenU - 2),
    preferOuterFromStart: true,
  );
  final rightCandidates = _findBoundaryPeaks(
    uEnergy,
    (halfDiag + w * 0.08).round().clamp(2, lenU - 3),
    lenU - 3,
    preferOuterFromStart: false,
  );
  final topCandidates = _findBoundaryPeaks(
    vEnergy,
    2,
    (halfDiag - h * 0.08).round().clamp(3, lenV - 2),
    preferOuterFromStart: true,
  );
  final bottomCandidates = _findBoundaryPeaks(
    vEnergy,
    (halfDiag + h * 0.08).round().clamp(2, lenV - 3),
    lenV - 3,
    preferOuterFromStart: false,
  );

  if (leftCandidates.isEmpty ||
      rightCandidates.isEmpty ||
      topCandidates.isEmpty ||
      bottomCandidates.isEmpty) {
    return null;
  }

  CardCorners? best;
  double bestPairScore = -1;
  final imgArea = (w * h).toDouble();

  for (final l in leftCandidates) {
    for (final r in rightCandidates) {
      final pw = (r - l).toDouble();
      if (pw < w * 0.25) continue;
      for (final t in topCandidates) {
        for (final b in bottomCandidates) {
          final ph = (b - t).toDouble();
          if (ph < h * 0.20) continue;
          final areaRatio = (pw * ph) / imgArea;
          if (areaRatio < 0.14 || areaRatio > 0.92) continue;
          final aspect = math.max(pw, ph) / math.min(pw, ph);
          if (aspect < 1.20 || aspect > 2.35) continue;

          final edgeSum = uEnergy[l] + uEnergy[r] + vEnergy[t] + vEnergy[b];
          final aspectBonus =
              1.0 - ((aspect - 1.62).abs() * 0.25).clamp(0.0, 0.4);
          final score = edgeSum * aspectBonus;
          if (score > bestPairScore) {
            bestPairScore = score;
            Offset toNorm(int uIdx, int vIdx) {
              final u = (uIdx - halfDiag).toDouble();
              final v = (vIdx - halfDiag).toDouble();
              final wx = u * cosT - v * sinT + cx;
              final wy = u * sinT + v * cosT + cy;
              return Offset(wx / w, wy / h);
            }

            best = CardCorners.ordered([
              toNorm(l, t),
              toNorm(r, t),
              toNorm(r, b),
              toNorm(l, b),
            ]);
          }
        }
      }
    }
  }
  return best;
}

List<int> _findBoundaryPeaks(
  Float64List energy,
  int start,
  int end, {
  required bool preferOuterFromStart,
}) {
  if (end <= start + 2) return const [];
  double maxVal = 0;
  double total = 0;
  for (int i = start; i <= end; i++) {
    total += energy[i];
    if (energy[i] > maxVal) maxVal = energy[i];
  }
  final avg = total / (end - start + 1);
  final minThresh = math.max(45.0, math.max(avg * 1.45, maxVal * 0.30));

  final peaks = <int>[];
  for (int i = start + 1; i < end; i++) {
    if (energy[i] >= minThresh &&
        energy[i] >= energy[i - 1] &&
        energy[i] >= energy[i + 1]) {
      peaks.add(i);
    }
  }
  if (peaks.isEmpty) return const [];

  final byStrength = List<int>.from(peaks)
    ..sort((a, b) => energy[b].compareTo(energy[a]));
  final selected = byStrength.take(2).toSet();
  selected.add(preferOuterFromStart ? peaks.first : peaks.last);
  return selected.toList(growable: false);
}

class _Line2D {
  const _Line2D(this.a, this.b, this.c); // a*x + b*y + c = 0
  final double a;
  final double b;
  final double c;

  Offset? intersect(_Line2D other) {
    final det = a * other.b - other.a * b;
    if (det.abs() < 1e-6) return null;
    final x = (b * other.c - other.b * c) / det;
    final y = (other.a * c - a * other.c) / det;
    return Offset(x, y);
  }
}

CardCorners? _refineQuadWithEdgeLines(
  CardCorners initial,
  _GradientField grad,
  int w,
  int h,
) {
  final pts = [
    Offset(initial.topLeft.dx * w, initial.topLeft.dy * h),
    Offset(initial.topRight.dx * w, initial.topRight.dy * h),
    Offset(initial.bottomRight.dx * w, initial.bottomRight.dy * h),
    Offset(initial.bottomLeft.dx * w, initial.bottomLeft.dy * h),
  ];

  final band = math.max(5.0, math.min(w, h) * 0.055);
  final topLine = _fitLineAlongEdge(pts[0], pts[1], grad, w, h, band);
  final rightLine = _fitLineAlongEdge(pts[1], pts[2], grad, w, h, band);
  final bottomLine = _fitLineAlongEdge(pts[2], pts[3], grad, w, h, band);
  final leftLine = _fitLineAlongEdge(pts[3], pts[0], grad, w, h, band);

  if (topLine == null ||
      rightLine == null ||
      bottomLine == null ||
      leftLine == null) {
    return null;
  }

  final tl = topLine.intersect(leftLine);
  final tr = topLine.intersect(rightLine);
  final br = bottomLine.intersect(rightLine);
  final bl = bottomLine.intersect(leftLine);
  if (tl == null || tr == null || br == null || bl == null) return null;

  return CardCorners.ordered([
    Offset(tl.dx / w, tl.dy / h),
    Offset(tr.dx / w, tr.dy / h),
    Offset(br.dx / w, br.dy / h),
    Offset(bl.dx / w, bl.dy / h),
  ]);
}

_Line2D? _fitLineAlongEdge(
  Offset a,
  Offset b,
  _GradientField grad,
  int w,
  int h,
  double band,
) {
  final ab = b - a;
  final len = ab.distance;
  if (len < 12) return null;
  final tx = ab.dx / len;
  final ty = ab.dy / len;
  final nx = -ty;
  final ny = tx;

  final samplesX = <double>[];
  final samplesY = <double>[];
  final samplesW = <double>[];

  final steps = len.round().clamp(16, 200);
  final iStart = (steps * 0.10).round();
  final iEnd = (steps * 0.90).round();

  for (int s = iStart; s <= iEnd; s++) {
    final t = s / steps;
    final px = a.dx + ab.dx * t;
    final py = a.dy + ab.dy * t;

    double bestMag = 0;
    double bestX = px;
    double bestY = py;
    for (int d = -band.round(); d <= band.round(); d++) {
      final sx = (px + nx * d).round();
      final sy = (py + ny * d).round();
      if (sx < 1 || sx >= w - 1 || sy < 1 || sy >= h - 1) continue;
      final idx = sy * w + sx;
      final orthoMag = (grad.gx[idx] * nx + grad.gy[idx] * ny).abs();
      if (orthoMag > bestMag) {
        bestMag = orthoMag;
        bestX = sx.toDouble();
        bestY = sy.toDouble();
      }
    }

    if (bestMag >= 10.0) {
      samplesX.add(bestX);
      samplesY.add(bestY);
      samplesW.add(bestMag);
    }
  }

  if (samplesX.length < 6) {
    return _Line2D(nx, ny, -(nx * a.dx + ny * a.dy));
  }

  final weights = List<double>.from(samplesW);
  _Line2D? fitted;
  for (int iter = 0; iter < 2; iter++) {
    double wSum = 0;
    double meanX = 0;
    double meanY = 0;
    for (int i = 0; i < samplesX.length; i++) {
      wSum += weights[i];
      meanX += weights[i] * samplesX[i];
      meanY += weights[i] * samplesY[i];
    }
    if (wSum <= 1e-6) break;
    meanX /= wSum;
    meanY /= wSum;

    double sxx = 0;
    double syy = 0;
    double sxy = 0;
    for (int i = 0; i < samplesX.length; i++) {
      final dx = samplesX[i] - meanX;
      final dy = samplesY[i] - meanY;
      sxx += weights[i] * dx * dx;
      syy += weights[i] * dy * dy;
      sxy += weights[i] * dx * dy;
    }

    final trace = sxx + syy;
    final diff = sxx - syy;
    final disc = math.sqrt(diff * diff + 4 * sxy * sxy);
    final lambdaMin = 0.5 * (trace - disc);
    double na = sxy;
    double nb = lambdaMin - sxx;
    if (na.abs() < 1e-6 && nb.abs() < 1e-6) {
      na = nx;
      nb = ny;
    } else {
      final nLen = math.sqrt(na * na + nb * nb);
      na /= nLen;
      nb /= nLen;
    }
    final nc = -(na * meanX + nb * meanY);
    fitted = _Line2D(na, nb, nc);

    for (int i = 0; i < samplesX.length; i++) {
      final dist = (na * samplesX[i] + nb * samplesY[i] + nc).abs();
      weights[i] = dist <= 2.5 ? samplesW[i] : samplesW[i] * 0.05;
    }
  }

  return fitted ?? _Line2D(nx, ny, -(nx * a.dx + ny * a.dy));
}

bool _isValidCardQuad(CardCorners quad, int w, int h) {
  if (!quad.isConvex) return false;
  final areaRatio = quad.area;
  if (areaRatio < 0.14 || areaRatio > 0.94) return false;
  final rect = quad.boundingRect;
  // Reject full-frame-spanning strips that hug both opposite borders
  final hugsTopAndBottom = rect.top <= 0.015 && rect.bottom >= 0.985;
  final hugsLeftAndRight = rect.left <= 0.015 && rect.right >= 0.985;
  if (hugsTopAndBottom && rect.width < 0.60) return false;
  if (hugsLeftAndRight && rect.height < 0.55) return false;

  final aspect = quad.aspectRatioForSize(w, h);
  if (aspect < 1.20 || aspect > 2.35) return false;
  final skew = quad.perspectiveSkewForSize(w, h);
  if (skew > 1.55) return false;
  return quad.hasValidCornerAngles(w, h);
}

double _scoreQuad(
  CardCorners quad,
  Uint8List smoothLuma,
  Uint8List? smoothBorder,
  _GradientField grad,
  int w,
  int h,
) {
  final pts = [
    Offset(quad.topLeft.dx * w, quad.topLeft.dy * h),
    Offset(quad.topRight.dx * w, quad.topRight.dy * h),
    Offset(quad.bottomRight.dx * w, quad.bottomRight.dy * h),
    Offset(quad.bottomLeft.dx * w, quad.bottomLeft.dy * h),
  ];

  double edgeSupportSum = 0;
  int supportedSamples = 0;
  int totalSamples = 0;
  double innerOuterContrast = 0;
  int contrastSamples = 0;
  double minEdgeSupportFrac = 1.0;

  for (int e = 0; e < 4; e++) {
    final p0 = pts[e];
    final p1 = pts[(e + 1) % 4];
    final dir = p1 - p0;
    final len = dir.distance;
    if (len < 10) return -1e9;
    final tx = dir.dx / len;
    final ty = dir.dy / len;
    final outNx = ty;
    final outNy = -tx;

    const samples = 24;
    int sideSupported = 0;
    int sideTotal = 0;
    for (int s = 2; s < samples - 2; s++) {
      final t = s / samples;
      final bx = p0.dx + dir.dx * t;
      final by = p0.dy + dir.dy * t;

      double localMax = 0;
      for (int d = -2; d <= 2; d++) {
        final sx = (bx + outNx * d).round();
        final sy = (by + outNy * d).round();
        if (sx < 1 || sx >= w - 1 || sy < 1 || sy >= h - 1) continue;
        final idx = sy * w + sx;
        final orthoMag = (grad.gx[idx] * outNx + grad.gy[idx] * outNy).abs();
        if (orthoMag > localMax) localMax = orthoMag;
      }
      totalSamples++;
      sideTotal++;
      edgeSupportSum += math.min(localMax, 80.0);
      if (localMax >= 9.0) {
        supportedSamples++;
        sideSupported++;
      }

      final inX = (bx - outNx * 5).round();
      final inY = (by - outNy * 5).round();
      final outX = (bx + outNx * 6).round();
      final outY = (by + outNy * 6).round();
      if (inX >= 0 &&
          inX < w &&
          inY >= 0 &&
          inY < h &&
          outX >= 0 &&
          outX < w &&
          outY >= 0 &&
          outY < h) {
        final inIdx = inY * w + inX;
        final outIdx = outY * w + outX;
        double sep = (smoothLuma[inIdx] - smoothLuma[outIdx]).abs().toDouble();
        if (smoothBorder != null) {
          final bSep =
              (smoothBorder[inIdx] - smoothBorder[outIdx]).abs().toDouble();
          if (bSep > sep) sep = bSep;
        }
        innerOuterContrast += math.min(sep, 90.0);
        contrastSamples++;
      }
    }

    if (sideTotal > 0) {
      final frac = sideSupported / sideTotal;
      if (frac < minEdgeSupportFrac) minEdgeSupportFrac = frac;
    }
  }

  // Every single side of the 4-corner card boundary must have real edge support!
  // This rejects wall-shadow strips where top/bottom edges sit blindly on image borders.
  if (totalSamples == 0 || minEdgeSupportFrac < 0.35) return -1e9;

  // Guard against crops where half of the quad is blank wall/background
  final rect = quad.boundingRect;
  final x0 = (rect.left * w).round().clamp(1, w - 3);
  final x1 = (rect.right * w).round().clamp(x0 + 2, w - 2);
  final y0 = (rect.top * h).round().clamp(1, h - 3);
  final y1 = (rect.bottom * h).round().clamp(y0 + 2, h - 2);
  final xm = (x0 + x1) ~/ 2;
  final ym = (y0 + y1) ~/ 2;

  double quadEdgeAvg(int ax, int ay, int bx, int by) {
    double sum = 0;
    int cnt = 0;
    for (int y = ay; y < by; y++) {
      final row = y * w;
      for (int x = ax; x < bx; x++) {
        sum += grad.mag[row + x];
        cnt++;
      }
    }
    return cnt > 0 ? sum / cnt : 0.0;
  }

  final topHalfDetail = quadEdgeAvg(x0 + 3, y0 + 3, x1 - 3, ym);
  final botHalfDetail = quadEdgeAvg(x0 + 3, ym, x1 - 3, y1 - 3);
  final leftHalfDetail = quadEdgeAvg(x0 + 3, y0 + 3, xm, y1 - 3);
  final rightHalfDetail = quadEdgeAvg(xm, y0 + 3, x1 - 3, y1 - 3);
  final maxHalf = math.max(
    math.max(topHalfDetail, botHalfDetail),
    math.max(leftHalfDetail, rightHalfDetail),
  );
  final minHalf = math.min(
    math.min(topHalfDetail, botHalfDetail),
    math.min(leftHalfDetail, rightHalfDetail),
  );
  if (maxHalf > 10.0 && minHalf < 2.0) {
    // Reject crops where one half is high-detail card and the other half is blank wall
    return -1e9;
  }

  final avgEdge = edgeSupportSum / totalSamples;
  final supportFrac = supportedSamples / totalSamples;
  final avgSep =
      contrastSamples > 0 ? innerOuterContrast / contrastSamples : 0.0;

  final aspect = quad.aspectRatioForSize(w, h);
  final aspectScore =
      8.0 * (1.0 - ((aspect - 1.62).abs() / 0.8).clamp(0.0, 1.0));
  final area = quad.area;
  final areaBonus = area >= 0.20 && area <= 0.88 ? 4.0 : 0.0;

  return (avgEdge * supportFrac * 1.15) +
      (avgSep * 0.45) +
      aspectScore +
      areaBonus;
}

class CardStabilityTracker {
  CardStabilityTracker({
    this.stabilityThreshold = 3,
    this.maxCornerDelta = 0.08,
    this.autoDetectDuration = Duration.zero,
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
    final totalMs = autoDetectDuration.inMilliseconds;
    if (totalMs > 0) {
      _progress = (elapsedMs / totalMs).clamp(0.0, 1.0);
    } else {
      _progress =
          (_stableCount / math.max(1, stabilityThreshold)).clamp(0.0, 1.0);
    }

    if (_stableCount >= stabilityThreshold && elapsedMs >= totalMs) {
      _progress = 1.0;
      return CardDetectionStatus.readyToCapture;
    }
    return CardDetectionStatus.stabilizing;
  }
}
