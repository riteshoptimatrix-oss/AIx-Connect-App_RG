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
  });

  final bool isActive;
  final bool isProcessingOcr;
  final String sideLabel;
  final Future<void> Function(Uint8List bytes, String filename) onCardCaptured;
  final VoidCallback onManualGalleryTap;
  final VoidCallback onCameraUnavailable;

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
  bool _receivedStreamFrame = false;
  Timer? _fallbackStreamCheckTimer;
  Timer? _fallbackAutoCaptureTimer;
  DateTime? _fallbackStartedAt;
  String? _permissionError;
  DateTime _lastAnalyzedAt = DateTime.fromMillisecondsSinceEpoch(0);

  CardDetectionStatus _detectionStatus = CardDetectionStatus.searching;
  CardCorners? _detectedCorners;
  int _stableCount = 0;
  double _autoDetectProgress = 0.0;
  int _remainingSeconds = 2;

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
    });

    try {
      final cameras =
          await availableCameras().timeout(const Duration(seconds: 3));
      if (!mounted || _isDisposed) return;

      if (cameras.isEmpty) {
        widget.onCameraUnavailable();
        return;
      }

      final backCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        backCamera,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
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
              'Camera permission is required for automatic card scanning.';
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

    _receivedStreamFrame = false;
    _cancelFallbackTimers();

    try {
      await controller.startImageStream((CameraImage image) {
        _receivedStreamFrame = true;
        _fallbackAutoCaptureTimer?.cancel();
        _processCameraFrame(image);
      });
    } catch (_) {
      // Some platforms/webcams may not support startImageStream; fallback timer handles 2s auto-detect.
    }

    if (_autoDetectEnabled) {
      _fallbackStreamCheckTimer = Timer(const Duration(milliseconds: 350), () {
        if (!mounted ||
            _isDisposed ||
            _receivedStreamFrame ||
            !_autoDetectEnabled ||
            _isCapturing ||
            widget.isProcessingOcr) {
          return;
        }
        _startFallbackAutoCaptureTimer();
      });
    }
  }

  void _startFallbackAutoCaptureTimer() {
    _fallbackAutoCaptureTimer?.cancel();
    _fallbackStartedAt = DateTime.now();
    setState(() {
      _detectionStatus = CardDetectionStatus.stabilizing;
      _autoDetectProgress = 0.0;
      _remainingSeconds = 1;
    });

    _fallbackAutoCaptureTimer = Timer.periodic(
      const Duration(milliseconds: 60),
      (timer) {
        if (!mounted ||
            _isDisposed ||
            !_autoDetectEnabled ||
            _isCapturing ||
            widget.isProcessingOcr) {
          timer.cancel();
          return;
        }
        final elapsedMs =
            DateTime.now().difference(_fallbackStartedAt!).inMilliseconds;
        final progress = (elapsedMs / 650).clamp(0.0, 1.0);
        final remaining = ((650 - elapsedMs) / 1000).ceil().clamp(0, 1);

        if (elapsedMs >= 650) {
          timer.cancel();
          setState(() {
            _detectionStatus = CardDetectionStatus.readyToCapture;
            _autoDetectProgress = 1.0;
            _remainingSeconds = 0;
          });
          _captureAndSubmit(autoTriggered: true);
        } else {
          setState(() {
            _detectionStatus = CardDetectionStatus.stabilizing;
            _autoDetectProgress = progress;
            _remainingSeconds = remaining;
          });
        }
      },
    );
  }

  void _cancelFallbackTimers() {
    _fallbackStreamCheckTimer?.cancel();
    _fallbackStreamCheckTimer = null;
    _fallbackAutoCaptureTimer?.cancel();
    _fallbackAutoCaptureTimer = null;
    _fallbackStartedAt = null;
  }

  void _toggleAutoDetect() {
    setState(() {
      _autoDetectEnabled = !_autoDetectEnabled;
      _stabilityTracker.reset();
      _detectionStatus = CardDetectionStatus.searching;
      _detectedCorners = null;
      _stableCount = 0;
      _autoDetectProgress = 0.0;
      _remainingSeconds = 2;
    });
    _cancelFallbackTimers();
    if (_autoDetectEnabled && !_receivedStreamFrame && _controller != null) {
      _startFallbackAutoCaptureTimer();
    }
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

    if (image.planes.isEmpty) return;
    _isAnalyzingFrame = true;

    try {
      final luma = Uint8List.fromList(image.planes.first.bytes);
      final result = await compute(
        analyzeLumaFrame,
        FrameAnalysisInput(
          lumaBytes: luma,
          width: image.width,
          height: image.height,
        ),
      );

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

    _isCapturing = true;
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      final XFile picture = await controller.takePicture();
      final rawBytes = await picture.readAsBytes();
      final processed = cropAndNormalizeCardImage(
        rawBytes: rawBytes,
        detectedCorners: autoTriggered ? _detectedCorners : null,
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
        await _startFrameStream(controller);
        return;
      }

      await widget.onCardCaptured(
        processed.bytes,
        '${widget.sideLabel.toLowerCase().replaceAll(' ', '_')}.jpg',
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
      _isCapturing = false;
      _stabilityTracker.reset();
      if (mounted &&
          !_isDisposed &&
          widget.isActive &&
          !widget.isProcessingOcr &&
          _controller != null) {
        await _startFrameStream(_controller!);
      }
    }
  }

  Future<void> _disposeCamera() async {
    _cancelFallbackTimers();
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
              size: 40,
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
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: _initializeCamera,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Grant Camera Access'),
                ),
                OutlinedButton.icon(
                  onPressed: widget.onManualGalleryTap,
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Upload from Gallery'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (_isInitializing || _controller == null || !_controller!.value.isInitialized) {
      return Container(
        height: 320,
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(22),
        ),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
              SizedBox(height: 12),
              Text(
                'Starting automatic card camera...',
                style: TextStyle(color: Colors.white, fontSize: 13.5),
              ),
            ],
          ),
        ),
      );
    }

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
                    isProcessing: widget.isProcessingOcr || _isCapturing,
                    sideLabel: widget.sideLabel,
                    detectedCorners: _detectedCorners,
                    autoDetectEnabled: _autoDetectEnabled,
                    autoDetectProgress: _autoDetectProgress,
                    remainingSeconds: _remainingSeconds,
                  ),
                ],
              ),
            ),
            Container(
              color: const Color(0xFF121626),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: widget.isProcessingOcr
                        ? null
                        : widget.onManualGalleryTap,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.35),
                      ),
                    ),
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: const Text('Gallery'),
                  ),
                  OutlinedButton.icon(
                    onPressed: widget.isProcessingOcr || _isCapturing
                        ? null
                        : _toggleAutoDetect,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _autoDetectEnabled
                          ? AppColors.success
                          : Colors.white70,
                      side: BorderSide(
                        color: _autoDetectEnabled
                            ? AppColors.success.withValues(alpha: 0.7)
                            : Colors.white.withValues(alpha: 0.35),
                      ),
                    ),
                    icon: Icon(
                      _autoDetectEnabled
                          ? Icons.auto_awesome_rounded
                          : Icons.pause_circle_outline_rounded,
                      size: 18,
                    ),
                    label: Text(_autoDetectEnabled ? 'Auto <1s: ON' : 'Auto <1s: OFF'),
                  ),
                  ElevatedButton.icon(
                    onPressed: widget.isProcessingOcr || _isCapturing
                        ? null
                        : () => _captureAndSubmit(autoTriggered: false),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.ceruleanAccent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    icon: const Icon(Icons.camera_alt_outlined, size: 18),
                    label: const Text('Manual Capture'),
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
