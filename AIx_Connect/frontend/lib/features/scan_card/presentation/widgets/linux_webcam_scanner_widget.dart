import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../services/card_frame_analyzer.dart';
import '../../services/card_image_processor.dart';
import 'auto_scanner_overlay.dart';

FrameAnalysisResult _analyzeJpegFrame(Uint8List jpegBytes) {
  final decoded = img.decodeJpg(jpegBytes);
  if (decoded == null) {
    return const FrameAnalysisResult(
      cardDetected: false,
      isSharp: false,
      isWellLit: false,
      sharpnessScore: 0,
      brightness: 0,
      contrast: 0,
    );
  }
  final gray = img.grayscale(decoded);
  final luma = Uint8List(gray.width * gray.height);
  int idx = 0;
  for (int y = 0; y < gray.height; y++) {
    for (int x = 0; x < gray.width; x++) {
      luma[idx++] = gray.getPixel(x, y).r.toInt();
    }
  }
  return analyzeLumaFrame(
    FrameAnalysisInput(
      lumaBytes: luma,
      width: gray.width,
      height: gray.height,
    ),
  );
}

class LinuxWebcamScannerWidget extends StatefulWidget {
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
  State<LinuxWebcamScannerWidget> createState() =>
      _LinuxWebcamScannerWidgetState();
}

class _LinuxWebcamScannerWidgetState extends State<LinuxWebcamScannerWidget>
    with WidgetsBindingObserver {
  static const String _pythonWebcamScript = r'''
import sys, struct, time
try:
    import cv2
except Exception:
    sys.exit(2)
cap = cv2.VideoCapture(0)
if not cap.isOpened():
    sys.exit(3)
cap.set(cv2.CAP_PROP_FRAME_WIDTH, 1280)
cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 720)
out = sys.stdout.buffer
try:
    while True:
        ok, frame = cap.read()
        if not ok or frame is None:
            time.sleep(0.05)
            continue
        ok_enc, buf = cv2.imencode(".jpg", frame, [int(cv2.IMWRITE_JPEG_QUALITY), 85])
        if not ok_enc:
            continue
        data = buf.tobytes()
        out.write(struct.pack(">I", len(data)))
        out.write(data)
        out.flush()
        time.sleep(0.06)
except BrokenPipeError:
    pass
finally:
    cap.release()
''';

  final CardStabilityTracker _stabilityTracker = CardStabilityTracker(
    stabilityThreshold: 3,
    maxCornerDelta: 0.08,
    autoDetectDuration: const Duration(milliseconds: 650),
  );

  Process? _process;
  StreamSubscription<List<int>>? _stdoutSub;
  final List<int> _buffer = <int>[];

  Uint8List? _latestFrame;
  bool _isInitializing = false;
  bool _isDisposed = false;
  bool _isAnalyzing = false;
  bool _isCapturing = false;
  bool _autoDetectEnabled = true;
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
    if (widget.isActive) {
      _startWebcam();
    }
  }

  @override
  void didUpdateWidget(covariant LinuxWebcamScannerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _startWebcam();
    } else if (!widget.isActive && oldWidget.isActive) {
      _stopWebcam();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.isActive) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _stopWebcam();
    } else if (state == AppLifecycleState.resumed) {
      _startWebcam();
    }
  }

  String? _findPythonExecutable() {
    final cwd = Directory.current.path;
    final candidates = [
      '$cwd/../backend/.venv/bin/python3',
      '$cwd/backend/.venv/bin/python3',
      '/home/ritesh/Desktop/Projects Data/AIx_Connect/backend/.venv/bin/python3',
      'python3',
    ];
    for (final path in candidates) {
      if (path == 'python3' || File(path).existsSync()) {
        return path;
      }
    }
    return null;
  }

  Future<void> _startWebcam() async {
    if (_isDisposed || _process != null) return;
    if (Platform.environment.containsKey('FLUTTER_TEST') ||
        !File('/dev/video0').existsSync()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isDisposed) {
          widget.onCameraUnavailable();
        }
      });
      return;
    }

    final pythonBin = _findPythonExecutable();
    if (pythonBin == null) {
      widget.onCameraUnavailable();
      return;
    }

    setState(() {
      _isInitializing = true;
    });

    try {
      final proc = await Process.start(
        pythonBin,
        ['-c', _pythonWebcamScript],
      );
      if (!mounted || _isDisposed || !widget.isActive) {
        proc.kill();
        return;
      }

      _process = proc;
      _buffer.clear();
      _stabilityTracker.reset();

      _stdoutSub = proc.stdout.listen(
        _onStdoutBytes,
        onError: (_) {
          if (mounted && !_isDisposed && _latestFrame == null) {
            widget.onCameraUnavailable();
          }
        },
      );

      unawaited(
        proc.exitCode.then((code) {
          if (mounted &&
              !_isDisposed &&
              widget.isActive &&
              _latestFrame == null &&
              code != 0) {
            widget.onCameraUnavailable();
          }
        }),
      );
    } catch (_) {
      if (mounted && !_isDisposed) {
        widget.onCameraUnavailable();
      }
    }
  }

  void _onStdoutBytes(List<int> chunk) {
    if (_isDisposed || !mounted) return;
    _buffer.addAll(chunk);

    while (_buffer.length >= 4) {
      final len = (_buffer[0] << 24) |
          (_buffer[1] << 16) |
          (_buffer[2] << 8) |
          _buffer[3];
      if (len <= 0 || len > 10 * 1024 * 1024) {
        _buffer.clear();
        return;
      }
      if (_buffer.length < 4 + len) {
        return;
      }
      final frameBytes = Uint8List.fromList(_buffer.sublist(4, 4 + len));
      _buffer.removeRange(0, 4 + len);

      if (mounted && !_isDisposed) {
        setState(() {
          _latestFrame = frameBytes;
          _isInitializing = false;
        });
        _maybeAnalyzeFrame(frameBytes);
      }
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
      _remainingSeconds = 2;
    });
  }

  Future<void> _maybeAnalyzeFrame(Uint8List jpegBytes) async {
    if (!widget.isActive ||
        !_autoDetectEnabled ||
        widget.isProcessingOcr ||
        _isCapturing ||
        _isAnalyzing ||
        _isDisposed) {
      return;
    }

    final now = DateTime.now();
    if (now.difference(_lastAnalyzedAt).inMilliseconds < 120) {
      return;
    }
    _lastAnalyzedAt = now;
    _isAnalyzing = true;

    try {
      final result = await compute(_analyzeJpegFrame, jpegBytes);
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
        await _captureCurrentFrame(autoTriggered: true);
      }
    } catch (_) {
      // Ignore transient frame decode issues
    } finally {
      _isAnalyzing = false;
    }
  }

  Future<void> _captureCurrentFrame({required bool autoTriggered}) async {
    final frame = _latestFrame;
    if (frame == null || _isCapturing || widget.isProcessingOcr) return;

    setState(() {
      _isCapturing = true;
    });
    try {
      final processed = await processCardImageAsync(
        frame,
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
        return;
      }

      await widget.onCardCaptured(
        processed.bytes,
        '${widget.sideLabel.toLowerCase().replaceAll(' ', '_')}.jpg',
        processed.wasCropped,
        processed.fullImageBytes,
        processed.detectedCorners,
      );
    } finally {
      _stabilityTracker.reset();
      if (mounted && !_isDisposed) {
        setState(() {
          _isCapturing = false;
        });
      }
    }
  }

  Future<void> _stopWebcam() async {
    await _stdoutSub?.cancel();
    _stdoutSub = null;
    final proc = _process;
    _process = null;
    if (proc != null) {
      proc.kill(ProcessSignal.sigterm);
    }
    _buffer.clear();
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _stopWebcam();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isInitializing || _latestFrame == null) {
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
                'Opening device webcam for automatic card scanning...',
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
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(
                    _latestFrame!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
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
                    processingLabel: widget.processingLabel,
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
                        : () => _captureCurrentFrame(autoTriggered: false),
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
