import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../services/card_frame_analyzer.dart';
import '../../services/card_image_processor.dart';

/// Interactive 4-corner perspective crop editor shown when a card cannot be
/// auto-cropped cleanly (e.g. white card on white background) or when the user
/// taps "Crop" to fine-tune boundaries.
class CardCropEditorPage extends StatefulWidget {
  const CardCropEditorPage({
    super.key,
    required this.rawBytes,
    required this.sideLabel,
    this.initialCorners,
  });

  final Uint8List rawBytes;
  final String sideLabel;
  final CardCorners? initialCorners;

  @override
  State<CardCropEditorPage> createState() => _CardCropEditorPageState();
}

class _CardCropEditorPageState extends State<CardCropEditorPage> {
  late List<Offset> _corners; // [TL, TR, BR, BL] normalized [0..1]
  double _imageAspectRatio = 0.75;
  bool _isApplying = false;

  @override
  void initState() {
    super.initState();
    _corners = widget.initialCorners?.asList.toList() ??
        [
          const Offset(0.08, 0.28),
          const Offset(0.92, 0.28),
          const Offset(0.92, 0.68),
          const Offset(0.08, 0.68),
        ];
    _resolveImageDimensions();
  }

  Future<void> _resolveImageDimensions() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.rawBytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width.toDouble();
      final h = frame.image.height.toDouble();
      frame.image.dispose();
      codec.dispose();
      if (!mounted || w <= 0 || h <= 0) return;

      final ratio = w / h;
      setState(() {
        _imageAspectRatio = ratio;
        if (widget.initialCorners == null) {
          // Default to a centered business-card rectangle (~1.58:1) in image space
          final cardW = 0.84;
          final cardH = ((cardW * w) / 1.58 / h).clamp(0.24, 0.80);
          final top = ((1.0 - cardH) * 0.5).clamp(0.05, 0.90);
          final bottom = (top + cardH).clamp(top + 0.12, 0.95);
          _corners = [
            Offset(0.08, top),
            Offset(0.92, top),
            Offset(0.92, bottom),
            Offset(0.08, bottom),
          ];
        }
      });
    } catch (_) {}
  }

  Future<void> _applyCrop() async {
    if (_isApplying) return;
    setState(() => _isApplying = true);
    try {
      final ordered = CardCorners.ordered(_corners);
      final result = await cropCardWithCornersAsync(widget.rawBytes, ordered);
      if (!mounted) return;
      setState(() => _isApplying = false);

      if (!result.isValid) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.errorMessage ?? 'Unable to crop card with selected corners.',
            ),
            backgroundColor: AppColors.error,
          ),
        );
        return;
      }

      Navigator.of(context).pop(result.bytes);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isApplying = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cropping failed. Please adjust corners and retry.'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: const Color(0xFF121626),
        foregroundColor: Colors.white,
        title: Text('Crop ${widget.sideLabel}'),
        actions: [
          TextButton(
            onPressed: _isApplying
                ? null
                : () => Navigator.of(context).pop(widget.rawBytes),
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
            child: const Text('Use Full'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Text(
                'Drag the 4 corner circles to fit tightly around the business card edges.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: AspectRatio(
                    aspectRatio: _imageAspectRatio,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final w = constraints.maxWidth;
                        final h = constraints.maxHeight;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.memory(
                                widget.rawBytes,
                                fit: BoxFit.fill,
                              ),
                            ),
                            CustomPaint(
                              painter: _CropQuadPainter(corners: _corners),
                            ),
                            for (int i = 0; i < 4; i++)
                              Positioned(
                                left: _corners[i].dx * w - 22,
                                top: _corners[i].dy * h - 22,
                                width: 44,
                                height: 44,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanUpdate: (details) {
                                    setState(() {
                                      final cur = _corners[i];
                                      _corners[i] = Offset(
                                        (cur.dx + details.delta.dx / w)
                                            .clamp(0.0, 1.0),
                                        (cur.dy + details.delta.dy / h)
                                            .clamp(0.0, 1.0),
                                      );
                                    });
                                  },
                                  child: Center(
                                    child: Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: AppColors.ceruleanAccent,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 2.5,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.45),
                                            blurRadius: 6,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            Container(
              color: const Color(0xFF121626),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _isApplying ? null : _applyCrop,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.ceruleanAccent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 48),
                  ),
                  icon: _isApplying
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Icon(Icons.crop_rounded, size: 20),
                  label: Text(
                    _isApplying ? 'Straightening Card...' : 'Crop & Apply Card',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropQuadPainter extends CustomPainter {
  const _CropQuadPainter({required this.corners});

  final List<Offset> corners;

  @override
  void paint(Canvas canvas, Size size) {
    if (corners.length != 4) return;
    final pts = corners
        .map((c) => Offset(c.dx * size.width, c.dy * size.height))
        .toList(growable: false);

    final quadPath = Path()
      ..moveTo(pts[0].dx, pts[0].dy)
      ..lineTo(pts[1].dx, pts[1].dy)
      ..lineTo(pts[2].dx, pts[2].dy)
      ..lineTo(pts[3].dx, pts[3].dy)
      ..close();

    final outer = Path()..addRect(Offset.zero & size);
    final mask = Path.combine(PathOperation.difference, outer, quadPath);
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

    canvas.drawPath(
      quadPath,
      Paint()
        ..color = AppColors.ceruleanAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _CropQuadPainter oldDelegate) => true;
}
