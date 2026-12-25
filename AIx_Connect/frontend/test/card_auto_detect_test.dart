import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/features/scan_card/services/card_frame_analyzer.dart';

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
      final tracker = CardStabilityTracker();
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
      final tracker = CardStabilityTracker();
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
}
