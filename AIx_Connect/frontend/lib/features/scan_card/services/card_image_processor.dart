import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'card_frame_analyzer.dart';

class ProcessedCardImage {
  const ProcessedCardImage({
    required this.bytes,
    required this.isValid,
    this.wasCropped = false,
    this.fullImageBytes,
    this.detectedCorners,
    this.errorMessage,
  });

  final Uint8List bytes;
  final bool isValid;
  final bool wasCropped;
  final Uint8List? fullImageBytes;
  final CardCorners? detectedCorners;
  final String? errorMessage;
}

class CardProcessInput {
  const CardProcessInput({
    required this.rawBytes,
    this.hintCorners,
  });

  final Uint8List rawBytes;
  final CardCorners? hintCorners;
}

/// Async entry point suitable for `compute()` so UI stays responsive on both
/// camera capture and gallery selection.
Future<ProcessedCardImage> processCardImageAsync(
  Uint8List rawBytes, {
  CardCorners? hintCorners,
}) {
  return compute(
    _processCardImageIsolate,
    CardProcessInput(rawBytes: rawBytes, hintCorners: hintCorners),
  );
}

class CustomCropInput {
  const CustomCropInput({
    required this.rawBytes,
    required this.corners,
  });

  final Uint8List rawBytes;
  final CardCorners corners;
}

/// Applies exact 4-corner perspective warp on [rawBytes] using user-adjusted
/// normalized corners (in [0..1] display coordinates).
Future<ProcessedCardImage> cropCardWithCornersAsync(
  Uint8List rawBytes,
  CardCorners corners,
) {
  return compute(
    _cropCardWithCornersIsolate,
    CustomCropInput(rawBytes: rawBytes, corners: corners),
  );
}

ProcessedCardImage _cropCardWithCornersIsolate(CustomCropInput input) {
  final decoded = img.decodeImage(input.rawBytes);
  if (decoded == null) {
    return ProcessedCardImage(
      bytes: input.rawBytes,
      isValid: false,
      errorMessage: 'Unable to decode image for cropping.',
    );
  }
  img.Image working = img.bakeOrientation(decoded);
  final warped = warpCardPerspective(working, input.corners);
  if (warped == null || warped.width < 120 || warped.height < 80) {
    return ProcessedCardImage(
      bytes: input.rawBytes,
      isValid: false,
      errorMessage: 'Selected corners are too small. Please expand the crop area.',
    );
  }
  working = _capMaxDimension(warped);
  final encoded = Uint8List.fromList(img.encodeJpg(working, quality: 90));
  return ProcessedCardImage(
    bytes: encoded,
    isValid: true,
    wasCropped: true,
    detectedCorners: input.corners,
  );
}

img.Image _capMaxDimension(img.Image image, {int maxOutputDim = 1600}) {
  if (image.width <= maxOutputDim && image.height <= maxOutputDim) {
    return image;
  }
  if (image.width >= image.height) {
    return img.copyResize(
      image,
      width: maxOutputDim,
      interpolation: img.Interpolation.cubic,
    );
  }
  return img.copyResize(
    image,
    height: maxOutputDim,
    interpolation: img.Interpolation.cubic,
  );
}

ProcessedCardImage _processCardImageIsolate(CardProcessInput input) {
  return cropAndNormalizeCardImage(
    rawBytes: input.rawBytes,
    detectedCorners: input.hintCorners,
  );
}

/// Detects card boundaries (if not already tightly cropped), applies exact
/// 4-point perspective correction so the output is straight and rectangular
/// with no surrounding background, and preserves full resolution & clarity.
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

  if (working.width < 200 || working.height < 120) {
    return ProcessedCardImage(
      bytes: rawBytes,
      isValid: false,
      errorMessage: 'Card is too small in frame. Please move closer.',
    );
  }

  // Always run high-accuracy 4-corner detection directly on the full-resolution
  // image so gallery images and camera photos follow the exact same pipeline.
  CardCorners? corners = detectCardCornersFromImage(working);
  if (corners == null && detectedCorners != null) {
    final normalized = CardCorners.ordered(detectedCorners.asList).clampToUnit();
    if (normalized.isConvex &&
        normalized.area >= 0.12 &&
        normalized.area <= 0.96) {
      corners = normalized;
    }
  }

  final fullNormalized = _capMaxDimension(working);
  final fullBytes = Uint8List.fromList(img.encodeJpg(fullNormalized, quality: 90));

  bool wasCropped = false;
  if (corners != null) {
    final warped = warpCardPerspective(working, corners);
    if (warped != null && warped.width >= 200 && warped.height >= 120) {
      working = warped;
      wasCropped = true;
    }
  }

  if (!wasCropped) {
    return ProcessedCardImage(
      bytes: fullBytes,
      isValid: true,
      wasCropped: false,
      fullImageBytes: fullBytes,
      detectedCorners: corners,
    );
  }

  // Keep sharp, high-DPI clarity while keeping payload fast for OCR & previews
  working = _capMaxDimension(working);
  final encoded = Uint8List.fromList(img.encodeJpg(working, quality: 90));
  return ProcessedCardImage(
    bytes: encoded,
    isValid: true,
    wasCropped: true,
    fullImageBytes: fullBytes,
    detectedCorners: corners,
  );
}

/// Applies an exact 4-point projective (homography) transform with bilinear
/// interpolation so the detected card becomes a clean, straight rectangle
/// containing only the card itself.
img.Image? warpCardPerspective(img.Image src, CardCorners corners) {
  final ordered = CardCorners.ordered(corners.asList).clampToUnit();
  if (!ordered.isConvex) return null;

  final w = src.width.toDouble();
  final h = src.height.toDouble();

  final tl = Offset(ordered.topLeft.dx * w, ordered.topLeft.dy * h);
  final tr = Offset(ordered.topRight.dx * w, ordered.topRight.dy * h);
  final br = Offset(ordered.bottomRight.dx * w, ordered.bottomRight.dy * h);
  final bl = Offset(ordered.bottomLeft.dx * w, ordered.bottomLeft.dy * h);

  final widthTop = (tr - tl).distance;
  final widthBottom = (br - bl).distance;
  final heightLeft = (bl - tl).distance;
  final heightRight = (br - tr).distance;

  final outW = math.max(widthTop, widthBottom).round();
  final outH = math.max(heightLeft, heightRight).round();
  if (outW < 100 || outH < 60) return null;

  final dstPts = [
    const Offset(0, 0),
    Offset((outW - 1).toDouble(), 0),
    Offset((outW - 1).toDouble(), (outH - 1).toDouble()),
    Offset(0, (outH - 1).toDouble()),
  ];
  final srcPts = [tl, tr, br, bl];

  // Solve inverse homography: destination (u, v) -> source (x, y)
  final hMat = _solveHomography(dstPts, srcPts);
  if (hMat == null) return null;

  final out = img.Image(width: outW, height: outH, numChannels: 3);
  final maxSrcX = src.width - 1;
  final maxSrcY = src.height - 1;

  for (int v = 0; v < outH; v++) {
    final h01v = hMat[1] * v + hMat[2];
    final h31v = hMat[4] * v + hMat[5];
    final h61v = hMat[7] * v + hMat[8];

    for (int u = 0; u < outW; u++) {
      final denom = hMat[6] * u + h61v;
      if (denom.abs() < 1e-8) continue;
      final sx = ((hMat[0] * u + h01v) / denom).clamp(0.0, maxSrcX.toDouble());
      final sy = ((hMat[3] * u + h31v) / denom).clamp(0.0, maxSrcY.toDouble());

      final x0 = sx.floor();
      final y0 = sy.floor();
      final x1 = math.min(x0 + 1, maxSrcX);
      final y1 = math.min(y0 + 1, maxSrcY);
      final fx = sx - x0;
      final fy = sy - y0;

      final p00 = src.getPixel(x0, y0);
      final p10 = src.getPixel(x1, y0);
      final p01 = src.getPixel(x0, y1);
      final p11 = src.getPixel(x1, y1);

      final w00 = (1.0 - fx) * (1.0 - fy);
      final w10 = fx * (1.0 - fy);
      final w01 = (1.0 - fx) * fy;
      final w11 = fx * fy;

      final r = (p00.r * w00 + p10.r * w10 + p01.r * w01 + p11.r * w11)
          .round()
          .clamp(0, 255);
      final g = (p00.g * w00 + p10.g * w10 + p01.g * w01 + p11.g * w11)
          .round()
          .clamp(0, 255);
      final b = (p00.b * w00 + p10.b * w10 + p01.b * w01 + p11.b * w11)
          .round()
          .clamp(0, 255);

      out.setPixelRgb(u, v, r, g, b);
    }
  }

  return out;
}

/// Solves 8x8 linear system for projective homography mapping `from` -> `to`.
Float64List? _solveHomography(List<Offset> from, List<Offset> to) {
  final a = List<Float64List>.generate(8, (_) => Float64List(9));

  for (int i = 0; i < 4; i++) {
    final u = from[i].dx;
    final v = from[i].dy;
    final x = to[i].dx;
    final y = to[i].dy;

    final r0 = i * 2;
    a[r0][0] = u;
    a[r0][1] = v;
    a[r0][2] = 1;
    a[r0][3] = 0;
    a[r0][4] = 0;
    a[r0][5] = 0;
    a[r0][6] = -u * x;
    a[r0][7] = -v * x;
    a[r0][8] = x;

    final r1 = r0 + 1;
    a[r1][0] = 0;
    a[r1][1] = 0;
    a[r1][2] = 0;
    a[r1][3] = u;
    a[r1][4] = v;
    a[r1][5] = 1;
    a[r1][6] = -u * y;
    a[r1][7] = -v * y;
    a[r1][8] = y;
  }

  // Gaussian elimination with partial pivoting
  for (int col = 0; col < 8; col++) {
    int pivot = col;
    double maxVal = a[col][col].abs();
    for (int row = col + 1; row < 8; row++) {
      final val = a[row][col].abs();
      if (val > maxVal) {
        maxVal = val;
        pivot = row;
      }
    }
    if (maxVal < 1e-10) return null;

    if (pivot != col) {
      final tmp = a[col];
      a[col] = a[pivot];
      a[pivot] = tmp;
    }

    final diag = a[col][col];
    for (int j = col; j < 9; j++) {
      a[col][j] /= diag;
    }

    for (int row = 0; row < 8; row++) {
      if (row == col) continue;
      final factor = a[row][col];
      if (factor == 0) continue;
      for (int j = col; j < 9; j++) {
        a[row][j] -= factor * a[col][j];
      }
    }
  }

  return Float64List.fromList([
    a[0][8],
    a[1][8],
    a[2][8],
    a[3][8],
    a[4][8],
    a[5][8],
    a[6][8],
    a[7][8],
    1.0,
  ]);
}
