import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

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
  ) onCardCaptured;
  final VoidCallback onManualGalleryTap;
  final VoidCallback onCameraUnavailable;
  final String processingLabel;

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}
