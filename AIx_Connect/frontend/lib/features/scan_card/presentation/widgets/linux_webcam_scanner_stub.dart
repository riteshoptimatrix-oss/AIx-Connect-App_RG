import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../services/card_frame_analyzer.dart';

class LinuxWebcamScannerWidget extends StatelessWidget {
  const LinuxWebcamScannerWidget({
    super.key,
    required this.isActive,
    required this.isProcessingOcr,
    required this.sideLabel,
    required this.onCardCaptured,
    required this.onManualGalleryTap,
    required this.onCameraUnavailable,
    this.processingLabel = 'Detecting & cropping card...',
  });

  final bool isActive;
  final bool isProcessingOcr;
  final String sideLabel;
  final Future<void> Function(
    Uint8List bytes,
    String filename,
    bool wasCropped,
    Uint8List? fullImageBytes,
    CardCorners? detectedCorners,
  ) onCardCaptured;
  final VoidCallback onManualGalleryTap;
  final VoidCallback onCameraUnavailable;
  final String processingLabel;

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}
