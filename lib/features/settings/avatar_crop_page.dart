import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/honey_pot.dart';
import '../../shared/widgets/paper_button.dart';

/// Instagram-style circular photo cropper (pure Flutter, zero extra packages).
/// Decodes natural dimensions so wide/tall photos can be panned edge-to-edge
/// and pinched to zoom inside the circle with zero distortion.
class AvatarCropPage extends StatefulWidget {
  const AvatarCropPage({required this.bytes, super.key});
  final Uint8List bytes;

  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  final _captureKey = GlobalKey();
  final _transform = TransformationController();
  double? _aspect;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_decodeAspect());
  }

  Future<void> _decodeAspect() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (mounted && w > 0 && h > 0) {
        setState(() => _aspect = w / h);
      }
    } catch (_) {
      // Leave default square aspect on decode failure.
    }
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final boundary =
          _captureKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) Navigator.pop(context, widget.bytes);
        return;
      }
      final image = await boundary.toImage(pixelRatio: 2.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) {
        throw StateError('Could not encode cropped image');
      }
      if (mounted) Navigator.pop(context, data.buffer.asUint8List());
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not crop this photo. Try another image.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final cropSize = math.min(screenW - 40, 320.0).clamp(220.0, 320.0);
    final aspect = _aspect ?? 1.0;
    final imgW = aspect >= 1.0 ? cropSize * aspect : cropSize;
    final imgH = aspect >= 1.0 ? cropSize : cropSize / aspect;
    final initOffsetX = -(imgW - cropSize) / 2;
    final initOffsetY = -(imgH - cropSize) / 2;
    if (_transform.value.isIdentity() &&
        (initOffsetX != 0 || initOffsetY != 0)) {
      _transform.value = Matrix4.translationValues(initOffsetX, initOffsetY, 0);
    }

    return Scaffold(
      backgroundColor: HoneyPot.night,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Adjust photo',
                    style: HoneyPot.type(20, 850, color: HoneyPot.vanilla),
                  ),
                  _BlockIconButton(
                    icon: Icons.close,
                    tooltip: 'Cancel',
                    inverse: true,
                    onTap: _saving ? () {} : () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Spacer(),
            Center(
              child: SizedBox.square(
                dimension: cropSize,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(
                      key: _captureKey,
                      child: ClipRect(
                        child: ColoredBox(
                          color: HoneyPot.night,
                          child: InteractiveViewer(
                            transformationController: _transform,
                            constrained: false,
                            boundaryMargin: EdgeInsets.all(cropSize * 0.25),
                            minScale: 1.0,
                            maxScale: 4.0,
                            child: SizedBox(
                              width: imgW,
                              height: imgH,
                              child: Image.memory(
                                widget.bytes,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => const Center(
                                  child: Icon(
                                    Icons.broken_image_outlined,
                                    color: HoneyPot.vanilla,
                                    size: 48,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const IgnorePointer(
                      child: CustomPaint(painter: _CircleMaskPainter()),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
              child: Text(
                'Pinch to zoom and drag to center your photo inside the circle.',
                textAlign: TextAlign.center,
                style: HoneyPot.type(14, 650, color: HoneyPot.vanilla),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: HoneyPot.type(
                    14,
                    700,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 12,
                children: [
                  PaperButton(
                    'Cancel',
                    inverse: true,
                    onPressed: _saving ? () {} : () => Navigator.pop(context),
                  ),
                  PaperButton(
                    _saving ? 'Cropping…' : 'Use photo',
                    highlighted: true,
                    onPressed: _confirm,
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

class _BlockIconButton extends StatelessWidget {
  const _BlockIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.inverse = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool inverse;

  @override
  Widget build(BuildContext context) {
    final fg = inverse ? HoneyPot.vanilla : HoneyPot.ink(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: fg, width: 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox.square(
              dimension: 48,
              child: Icon(icon, color: fg, size: 22),
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleMaskPainter extends CustomPainter {
  const _CircleMaskPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 2;
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: center, radius: radius));
    canvas.drawPath(mask, Paint()..color = const Color(0x99061D20));
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = HoneyPot.honey
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(covariant _CircleMaskPainter oldDelegate) => false;
}
