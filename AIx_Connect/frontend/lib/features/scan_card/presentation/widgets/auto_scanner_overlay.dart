import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../services/card_frame_analyzer.dart';

class AutoScannerOverlay extends StatelessWidget {
  const AutoScannerOverlay({
    super.key,
    required this.status,
    required this.stableCount,
    required this.stabilityThreshold,
    required this.isProcessing,
    required this.sideLabel,
    this.detectedCorners,
    this.autoDetectEnabled = true,
    this.autoDetectProgress = 0.0,
    this.remainingSeconds = 2,
    this.processingLabel = 'Detecting & cropping card...',
  });

  final CardDetectionStatus status;
  final int stableCount;
  final int stabilityThreshold;
  final bool isProcessing;
  final String sideLabel;
  final CardCorners? detectedCorners;
  final bool autoDetectEnabled;
  final double autoDetectProgress;
  final int remainingSeconds;
  final String processingLabel;

  String get _statusText {
    if (isProcessing) {
      return 'Processing your card...';
    }
    if (!autoDetectEnabled) {
      return 'Auto-detect paused • Tap Manual Capture';
    }
    switch (status) {
      case CardDetectionStatus.searching:
        return 'Hold card in frame • Auto-detects <1s';
      case CardDetectionStatus.lowLight:
        return 'Improve lighting for clearer detection.';
      case CardDetectionStatus.blurry:
        return 'Please hold the card steady.';
      case CardDetectionStatus.detected:
      case CardDetectionStatus.stabilizing:
        return 'Card detected • Capturing...';
      case CardDetectionStatus.readyToCapture:
        return 'Capturing automatically...';
    }
  }

  Color get _frameColor {
    if (isProcessing) return AppColors.ceruleanAccent;
    switch (status) {
      case CardDetectionStatus.readyToCapture:
        return AppColors.success;
      case CardDetectionStatus.detected:
      case CardDetectionStatus.stabilizing:
        return AppColors.ceruleanAccent;
      case CardDetectionStatus.lowLight:
      case CardDetectionStatus.blurry:
        return AppColors.amberGold;
      case CardDetectionStatus.searching:
        return Colors.white.withValues(alpha: 0.85);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(
          painter: _ScannerGuidePainter(
            frameColor: _frameColor,
            detectedCorners: detectedCorners,
          ),
        ),
        Positioned(
          top: 14,
          left: 14,
          right: 14,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: _frameColor.withValues(alpha: 0.7)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: _frameColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '$sideLabel • $_statusText',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (autoDetectEnabled &&
                  !isProcessing &&
                  (status == CardDetectionStatus.detected ||
                      status == CardDetectionStatus.stabilizing ||
                      status == CardDetectionStatus.readyToCapture)) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: 170,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: autoDetectProgress.clamp(0.0, 1.0),
                      minHeight: 6,
                      backgroundColor: Colors.white.withValues(alpha: 0.25),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        status == CardDetectionStatus.readyToCapture
                            ? AppColors.success
                            : AppColors.ceruleanAccent,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (isProcessing)
          Container(
            color: Colors.black.withValues(alpha: 0.45),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    processingLabel,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ScannerGuidePainter extends CustomPainter {
  const _ScannerGuidePainter({
    required this.frameColor,
    this.detectedCorners,
  });

  final Color frameColor;
  final CardCorners? detectedCorners;

  @override
  void paint(Canvas canvas, Size size) {
    final guideWidth = size.width * 0.86;
    final guideHeight = (guideWidth / 1.58).clamp(120.0, size.height * 0.68);
    final guideRect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: guideWidth,
      height: guideHeight,
    );

    // Subtle dark vignette outside guide frame
    final outerPath = Path()..addRect(Offset.zero & size);
    final innerPath = Path()
      ..addRRect(RRect.fromRectAndRadius(guideRect, const Radius.circular(14)));
    final maskPath = Path.combine(PathOperation.difference, outerPath, innerPath);
    canvas.drawPath(
      maskPath,
      Paint()..color = Colors.black.withValues(alpha: 0.42),
    );

    // Dashed/subtle guide border
    canvas.drawRRect(
      RRect.fromRectAndRadius(guideRect, const Radius.circular(14)),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Corner brackets / live 4-corner quadrilateral polygon
    if (detectedCorners != null) {
      final tl = Offset(
        detectedCorners!.topLeft.dx * size.width,
        detectedCorners!.topLeft.dy * size.height,
      );
      final tr = Offset(
        detectedCorners!.topRight.dx * size.width,
        detectedCorners!.topRight.dy * size.height,
      );
      final br = Offset(
        detectedCorners!.bottomRight.dx * size.width,
        detectedCorners!.bottomRight.dy * size.height,
      );
      final bl = Offset(
        detectedCorners!.bottomLeft.dx * size.width,
        detectedCorners!.bottomLeft.dy * size.height,
      );

      final quadPath = Path()
        ..moveTo(tl.dx, tl.dy)
        ..lineTo(tr.dx, tr.dy)
        ..lineTo(br.dx, br.dy)
        ..lineTo(bl.dx, bl.dy)
        ..close();

      canvas.drawPath(
        quadPath,
        Paint()
          ..color = frameColor.withValues(alpha: 0.14)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        quadPath,
        Paint()
          ..color = frameColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..strokeJoin = StrokeJoin.round,
      );

      final dotPaint = Paint()..color = frameColor;
      for (final corner in [tl, tr, br, bl]) {
        canvas.drawCircle(corner, 5.5, dotPaint);
      }
    } else {
      final cornerPaint = Paint()
        ..color = frameColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round;

      const len = 24.0;
      // Top-left
      canvas.drawLine(guideRect.topLeft, guideRect.topLeft + const Offset(len, 0), cornerPaint);
      canvas.drawLine(guideRect.topLeft, guideRect.topLeft + const Offset(0, len), cornerPaint);
      // Top-right
      canvas.drawLine(guideRect.topRight, guideRect.topRight + const Offset(-len, 0), cornerPaint);
      canvas.drawLine(guideRect.topRight, guideRect.topRight + const Offset(0, len), cornerPaint);
      // Bottom-left
      canvas.drawLine(guideRect.bottomLeft, guideRect.bottomLeft + const Offset(len, 0), cornerPaint);
      canvas.drawLine(guideRect.bottomLeft, guideRect.bottomLeft + const Offset(0, -len), cornerPaint);
      // Bottom-right
      canvas.drawLine(guideRect.bottomRight, guideRect.bottomRight + const Offset(-len, 0), cornerPaint);
      canvas.drawLine(guideRect.bottomRight, guideRect.bottomRight + const Offset(0, -len), cornerPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ScannerGuidePainter oldDelegate) {
    return oldDelegate.frameColor != frameColor ||
        oldDelegate.detectedCorners != detectedCorners;
  }
}
