import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../services/card_frame_analyzer.dart';
import '../../services/card_image_processor.dart';
import 'auto_scanner_overlay.dart';
import 'linux_webcam_scanner_stub.dart'
    if (dart.library.io) 'linux_webcam_scanner_widget.dart';

class AutoCameraScannerWidget extends StatefulWidget {
  const AutoCameraScannerWidget({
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
  State<AutoCameraScannerWidget> createState() =>
      _AutoCameraScannerWidgetState();
}

class _AutoCameraScannerWidgetState extends State<AutoCameraScannerWidget>
    with WidgetsBindingObserver {
  final CardStabilityTracker _stabilityTracker = CardStabilityTracker(
    stabilityThreshold: 3,
    maxCornerDelta: 0.08,
    autoDetectDuration: const Duration(milliseconds: 650),
  );

  CameraController? _controller;
  bool _isInitializing = false;
  bool _isDisposed = false;
  bool _isAnalyzingFrame = false;
  bool _isCapturing = false;
  bool _autoDetectEnabled = true;
  bool _flashOn = false;
  String? _permissionError;
  DateTime _lastAnalyzedAt = DateTime.fromMillisecondsSinceEpoch(0);

  CardDetectionStatus _detectionStatus = CardDetectionStatus.searching;
  CardCorners? _detectedCorners;
  int _stableCount = 0;
  double _autoDetectProgress = 0.0;
  int _remainingSeconds = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isActive && !_isLinuxDesktop) {
      _initializeCamera();
    }
  }

  bool get _isLinuxDesktop =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  @override
  void didUpdateWidget(covariant AutoCameraScannerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isLinuxDesktop) return;
    if (widget.isActive && !oldWidget.isActive) {
      _initializeCamera();
    } else if (!widget.isActive && oldWidget.isActive) {
      _disposeCamera();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.isActive || _isLinuxDesktop) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _disposeCamera();
    } else if (state == AppLifecycleState.resumed) {
      _initializeCamera();
    }
  }

  Future<void> _initializeCamera() async {
    if (_isDisposed) return;
    setState(() {
      _isInitializing = true;
      _permissionError = null;
      _flashOn = false;
    });

    try {
      final cameras =
          await availableCameras().timeout(const Duration(seconds: 4));
      if (!mounted || _isDisposed) return;

      if (cameras.isEmpty) {
        widget.onCameraUnavailable();
        return;
      }

      final backCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final imageFormat = defaultTargetPlatform == TargetPlatform.iOS
          ? ImageFormatGroup.bgra8888
          : ImageFormatGroup.yuv420;

      final controller = CameraController(
        backCamera,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: imageFormat,
      );

      await controller.initialize();
      if (!mounted || _isDisposed) {
        await controller.dispose();
        return;
      }

      _controller = controller;
      _stabilityTracker.reset();
      await _startFrameStream(controller);

      if (mounted && !_isDisposed) {
        setState(() {
          _isInitializing = false;
        });
      }
    } on CameraException catch (e) {
      if (!mounted || _isDisposed) return;
      if (e.code == 'CameraAccessDenied' ||
          e.code == 'CameraAccessDeniedWithoutPrompt' ||
          e.code == 'CameraAccessRestricted') {
        setState(() {
          _isInitializing = false;
          _permissionError =
              'Camera permission is required to scan business cards. You can grant access or pick an image from Gallery.';
        });
      } else {
        widget.onCameraUnavailable();
      }
    } on UnimplementedError {
      if (!mounted || _isDisposed) return;
      widget.onCameraUnavailable();
    } catch (_) {
      if (!mounted || _isDisposed) return;
      widget.onCameraUnavailable();
    }
  }

  Future<void> _startFrameStream(CameraController controller) async {
    if (!controller.value.isInitialized ||
        controller.value.isStreamingImages) {
      return;
    }

    try {
      await controller.startImageStream((CameraImage image) {
        _processCameraFrame(image);
      });
    } catch (_) {
      // Some platforms/webcams may not support startImageStream; manual capture remains active.
    }
  }

  void _toggleAutoDetect() {
    setState(() {
      _autoDetectEnabled = !_autoDetectEnabled;
      _stabilityTracker.reset();
      _detectionStatus = CardDetectionStatus.searching;
      _detectedCorners = null;
      _stableCount = 0;
      _autoDetectProgress = 0.0;
      _remainingSeconds = 1;
    });
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final nextFlash = !_flashOn;
    try {
      await controller.setFlashMode(
        nextFlash ? FlashMode.torch : FlashMode.off,
      );
      if (mounted) {
        setState(() => _flashOn = nextFlash);
      }
    } catch (_) {
      // Some devices/cameras do not support torch mode
    }
  }

  /// Computes clockwise rotation needed to align raw sensor CameraImage with upright preview.
  int _computeSensorRotation(CameraImage image) {
    final controller = _controller;
    if (controller == null) return 0;
    final sensorOri = controller.description.sensorOrientation;
    // If CameraImage buffer is already upright (e.g. iOS BGRA8888), no rotation needed.
    final isPortraitUi =
        MediaQuery.maybeOrientationOf(context) != Orientation.landscape;
    final bufferIsLandscape = image.width > image.height;
    if (isPortraitUi && bufferIsLandscape) {
      return sensorOri != 0 ? sensorOri : 90;
    }
    if (!isPortraitUi && !bufferIsLandscape) {
      return sensorOri != 0 ? sensorOri : 270;
    }
    return 0;
  }

  /// Extracts a contiguous 1-byte-per-pixel luma buffer from Android (YUV420/NV21)
  /// or iOS (BGRA8888), accounting for row stride padding and sensor rotation.
  FrameAnalysisInput? _buildFrameInput(CameraImage image) {
    if (image.planes.isEmpty) return null;
    final plane = image.planes.first;
    final width = image.width;
    final height = image.height;
    if (width <= 0 || height <= 0) return null;
    final rotation = _computeSensorRotation(image);

    if (image.format.group == ImageFormatGroup.bgra8888) {
      final bytes = plane.bytes;
      final stride = plane.bytesPerRow;
      if (bytes.length < stride * (height - 1) + width * 4) return null;
      final luma = Uint8List(width * height);
      for (int y = 0; y < height; y++) {
        final rowOffset = y * stride;
        final dstOffset = y * width;
        for (int x = 0; x < width; x++) {
          final px = rowOffset + x * 4;
          final b = bytes[px];
          final g = bytes[px + 1];
          final r = bytes[px + 2];
          luma[dstOffset + x] = ((299 * r + 587 * g + 114 * b) ~/ 1000);
        }
      }
      return FrameAnalysisInput(
        lumaBytes: luma,
        width: width,
        height: height,
        bytesPerRow: width,
        rotationDegrees: rotation,
      );
    }

    return FrameAnalysisInput(
      lumaBytes: Uint8List.fromList(plane.bytes),
      width: width,
      height: height,
      bytesPerRow: plane.bytesPerRow,
      rotationDegrees: rotation,
    );
  }

  Future<void> _processCameraFrame(CameraImage image) async {
    if (!widget.isActive ||
        !_autoDetectEnabled ||
        widget.isProcessingOcr ||
        _isCapturing ||
        _isAnalyzingFrame ||
        _isDisposed) {
      return;
    }

    final now = DateTime.now();
    if (now.difference(_lastAnalyzedAt).inMilliseconds < 120) {
      return;
    }
    _lastAnalyzedAt = now;

    final input = _buildFrameInput(image);
    if (input == null) return;
    _isAnalyzingFrame = true;

    try {
      final result = await compute(analyzeLumaFrame, input);

      if (!mounted ||
          _isDisposed ||
          _isCapturing ||
          !_autoDetectEnabled ||
          widget.isProcessingOcr) {
        return;
      }

      final nextStatus = _stabilityTracker.update(result);
      setState(() {
        _detectionStatus = nextStatus;
        _detectedCorners = result.corners;
        _stableCount = _stabilityTracker.stableCount;
        _autoDetectProgress = _stabilityTracker.progress;
        _remainingSeconds = _stabilityTracker.remainingSeconds;
      });

      if (nextStatus == CardDetectionStatus.readyToCapture) {
        await _captureAndSubmit(autoTriggered: true);
      }
    } catch (_) {
      // Ignore transient frame decoding issues
    } finally {
      _isAnalyzingFrame = false;
    }
  }

  Future<void> _captureAndSubmit({required bool autoTriggered}) async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _isCapturing ||
        widget.isProcessingOcr) {
      return;
    }

    setState(() {
      _isCapturing = true;
    });

    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      final XFile picture = await controller.takePicture();
      final rawBytes = await picture.readAsBytes();
      final processed = await processCardImageAsync(
        rawBytes,
        hintCorners: autoTriggered ? _detectedCorners : null,
      );

      if (!processed.isValid) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                processed.errorMessage ?? 'Please hold the card steady.',
              ),
              backgroundColor: AppColors.warning,
            ),
          );
        }
        _stabilityTracker.reset();
        if (mounted && !_isDisposed) {
          setState(() => _isCapturing = false);
          await _startFrameStream(controller);
        }
        return;
      }

      await widget.onCardCaptured(
        processed.bytes,
        '${widget.sideLabel.toLowerCase().replaceAll(' ', '_')}.jpg',
        processed.wasCropped,
        processed.fullImageBytes,
        processed.detectedCorners,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Capture failed. Retrying live detection...'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      _stabilityTracker.reset();
      if (mounted && !_isDisposed) {
        setState(() {
          _isCapturing = false;
        });
        if (widget.isActive &&
            !widget.isProcessingOcr &&
            _controller != null) {
          await _startFrameStream(_controller!);
        }
      }
    }
  }

  Future<void> _disposeCamera() async {
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      try {
        if (controller.value.isStreamingImages) {
          await controller.stopImageStream();
        }
      } catch (_) {}
      try {
        await controller.dispose();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _disposeCamera();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLinuxDesktop) {
      return LinuxWebcamScannerWidget(
        isActive: widget.isActive,
        isProcessingOcr: widget.isProcessingOcr,
        sideLabel: widget.sideLabel,
        onCardCaptured: widget.onCardCaptured,
        onManualGalleryTap: widget.onManualGalleryTap,
        onCameraUnavailable: widget.onCameraUnavailable,
        processingLabel: widget.processingLabel,
      );
    }

    if (_permissionError != null) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.surfaceWhite,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.borderLight),
        ),
        child: Column(
          children: [
            const Icon(
              Icons.no_photography_outlined,
              size: 42,
              color: AppColors.magentaRose,
            ),
            const SizedBox(height: 12),
            Text(
              _permissionError!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: _initializeCamera,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Grant Camera Access'),
                ),
                OutlinedButton.icon(
                  onPressed: widget.onManualGalleryTap,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Gallery'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (_isInitializing ||
        _controller == null ||
        !_controller!.value.isInitialized) {
      return Container(
        height: 360,
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
              const SizedBox(height: 12),
              const Text(
                'Starting card camera...',
                style: TextStyle(color: Colors.white, fontSize: 13.5),
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: widget.onManualGalleryTap,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.4)),
                ),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('Pick from Gallery'),
              ),
            ],
          ),
        ),
      );
    }

    final isBusy = widget.isProcessingOcr || _isCapturing;

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Container(
        color: Colors.black,
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: _controller!.value.aspectRatio > 0
                  ? 1 / _controller!.value.aspectRatio
                  : 4 / 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CameraPreview(_controller!),
                  AutoScannerOverlay(
                    status: _detectionStatus,
                    stableCount: _stableCount,
                    stabilityThreshold: _stabilityTracker.stabilityThreshold,
                    isProcessing: isBusy,
                    sideLabel: widget.sideLabel,
                    detectedCorners: _detectedCorners,
                    autoDetectEnabled: _autoDetectEnabled,
                    autoDetectProgress: _autoDetectProgress,
                    remainingSeconds: _remainingSeconds,
                    processingLabel: widget.processingLabel,
                  ),
                  Positioned(
                    bottom: 12,
                    right: 12,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: _flashOn ? 'Turn Flash Off' : 'Turn Flash On',
                        onPressed: isBusy ? null : _toggleFlash,
                        icon: Icon(
                          _flashOn
                              ? Icons.flash_on_rounded
                              : Icons.flash_off_rounded,
                          color: _flashOn ? AppColors.amberGold : Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              color: const Color(0xFF121626),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: isBusy ? null : widget.onManualGalleryTap,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.42),
                      ),
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: const Text('Gallery'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: isBusy
                          ? null
                          : () => _captureAndSubmit(autoTriggered: false),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.ceruleanAccent,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      icon: const Icon(Icons.camera_alt_rounded, size: 18),
                      label: const Text('Capture'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: isBusy ? null : _toggleAutoDetect,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _autoDetectEnabled
                          ? AppColors.success
                          : Colors.white70,
                      side: BorderSide(
                        color: _autoDetectEnabled
                            ? AppColors.success.withValues(alpha: 0.7)
                            : Colors.white.withValues(alpha: 0.35),
                      ),
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    icon: Icon(
                      _autoDetectEnabled
                          ? Icons.auto_awesome_rounded
                          : Icons.pause_circle_outline_rounded,
                      size: 18,
                    ),
                    label: Text(_autoDetectEnabled ? 'Auto' : 'Off'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
