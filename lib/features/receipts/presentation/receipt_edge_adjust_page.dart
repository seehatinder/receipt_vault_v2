import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as img;
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/services/receipt_edge_crop_service.dart';

class ReceiptEdgeAdjustPage extends StatefulWidget {
  const ReceiptEdgeAdjustPage({
    required this.imageBytes,
    required this.initialCorners,
    super.key,
  });

  final Uint8List imageBytes;
  final List<Offset> initialCorners;

  @override
  State<ReceiptEdgeAdjustPage> createState() => _ReceiptEdgeAdjustPageState();
}

class _ReceiptEdgeAdjustPageState extends State<ReceiptEdgeAdjustPage> {
  static const _fullFrame = <Offset>[
    Offset.zero,
    Offset(1, 0),
    Offset(1, 1),
    Offset(0, 1),
  ];

  final _service = const ReceiptEdgeCropService();
  final _stackKey = GlobalKey();
  late List<Offset> _corners;
  late final Future<List<int>> _dimensions;
  bool _cropping = false;
  bool _detecting = false;

  @override
  void initState() {
    super.initState();
    _corners = List<Offset>.of(widget.initialCorners);
    _dimensions = compute(_readImageDimensions, widget.imageBytes);
  }

  Future<void> _autoDetect() async {
    setState(() => _detecting = true);
    try {
      final corners = await _service.detectReceiptBounds(widget.imageBytes);
      if (mounted) setState(() => _corners = corners);
    } catch (error) {
      _showError('Could not detect receipt edges: $error');
    } finally {
      if (mounted) setState(() => _detecting = false);
    }
  }

  Future<void> _useSelection() async {
    setState(() => _cropping = true);
    try {
      final cropped = await _service.cropSelectedRegion(
        widget.imageBytes,
        _corners,
      );
      if (mounted) Navigator.of(context).pop(cropped);
    } catch (error) {
      _showError('Could not crop receipt: $error');
    } finally {
      if (mounted) setState(() => _cropping = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _dragCorner(int index, Offset globalPosition, Rect imageRect) {
    final renderBox =
        _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final local = renderBox.globalToLocal(globalPosition);
    final dx = ((local.dx - imageRect.left) / imageRect.width)
        .clamp(0.0, 1.0)
        .toDouble();
    final dy = ((local.dy - imageRect.top) / imageRect.height)
        .clamp(0.0, 1.0)
        .toDouble();
    const gap = 0.015;
    var next = Offset(dx, dy);
    switch (index) {
      case 0:
        next = Offset(
          dx.clamp(0.0, _corners[1].dx - gap).toDouble(),
          dy.clamp(0.0, _corners[3].dy - gap).toDouble(),
        );
      case 1:
        next = Offset(
          dx.clamp(_corners[0].dx + gap, 1.0).toDouble(),
          dy.clamp(0.0, _corners[2].dy - gap).toDouble(),
        );
      case 2:
        next = Offset(
          dx.clamp(_corners[3].dx + gap, 1.0).toDouble(),
          dy.clamp(_corners[1].dy + gap, 1.0).toDouble(),
        );
      case 3:
        next = Offset(
          dx.clamp(0.0, _corners[2].dx - gap).toDouble(),
          dy.clamp(_corners[0].dy + gap, 1.0).toDouble(),
        );
    }
    final candidate = List<Offset>.of(_corners)..[index] = next;
    if (_isConvex(candidate)) {
      setState(() => _corners = candidate);
    }
  }

  bool _isConvex(List<Offset> points) {
    var sign = 0;
    for (var index = 0; index < points.length; index++) {
      final a = points[index];
      final b = points[(index + 1) % points.length];
      final c = points[(index + 2) % points.length];
      final cross =
          (b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx);
      if (cross.abs() < 0.0001) return false;
      final currentSign = cross.sign.toInt();
      if (sign != 0 && currentSign != sign) return false;
      sign = currentSign;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.appSurface,
    appBar: AppBar(
      title: const Text(
        'Adjust Receipt Edges',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        TextButton(
          onPressed: _cropping || _detecting
              ? null
              : () => setState(() => _corners = List.of(_fullFrame)),
          child: const Text('Reset / Full'),
        ),
        IconButton(
          tooltip: 'Auto-Detect',
          onPressed: _cropping || _detecting ? null : _autoDetect,
          icon: _detecting
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.document_scanner_outlined),
        ),
      ],
    ),
    body: FutureBuilder<List<int>>(
      future: _dimensions,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Could not load photo: ${snapshot.error}'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final imageRect = _containRect(
              constraints.biggest,
              Size(snapshot.data![0].toDouble(), snapshot.data![1].toDouble()),
            );
            return Stack(
              key: _stackKey,
              children: [
                Positioned.fromRect(
                  rect: imageRect,
                  child: Image.memory(
                    widget.imageBytes,
                    fit: BoxFit.fill,
                    gaplessPlayback: true,
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _EdgeOverlayPainter(
                        imageRect: imageRect,
                        corners: _corners,
                      ),
                    ),
                  ),
                ),
                for (var index = 0; index < _corners.length; index++)
                  Positioned(
                    left:
                        imageRect.left +
                        _corners[index].dx * imageRect.width -
                        22,
                    top:
                        imageRect.top +
                        _corners[index].dy * imageRect.height -
                        22,
                    width: 44,
                    height: 44,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: (details) =>
                          _dragCorner(index, details.globalPosition, imageRect),
                      child: Center(
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.card, width: 2),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x55000000),
                                blurRadius: 4,
                                offset: Offset(0, 1),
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
        );
      },
    ),
    bottomNavigationBar: Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _cropping ? null : () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.onPrimary,
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Retake'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: _cropping || _detecting ? null : _useSelection,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: _cropping
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.onPrimary,
                          ),
                        )
                      : const Text('Use Selected Area'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

List<int> _readImageDimensions(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('Unsupported image data.');
  final oriented = img.bakeOrientation(decoded);
  return [oriented.width, oriented.height];
}

Rect _containRect(Size bounds, Size imageSize) {
  final scale = (bounds.width / imageSize.width)
      .clamp(0.0, bounds.height / imageSize.height)
      .toDouble();
  final width = imageSize.width * scale;
  final height = imageSize.height * scale;
  return Rect.fromLTWH(
    (bounds.width - width) / 2,
    (bounds.height - height) / 2,
    width,
    height,
  );
}

class _EdgeOverlayPainter extends CustomPainter {
  const _EdgeOverlayPainter({required this.imageRect, required this.corners});

  final Rect imageRect;
  final List<Offset> corners;

  @override
  void paint(Canvas canvas, Size size) {
    final polygon = Path()
      ..moveTo(
        imageRect.left + corners[0].dx * imageRect.width,
        imageRect.top + corners[0].dy * imageRect.height,
      );
    for (final corner in corners.skip(1)) {
      polygon.lineTo(
        imageRect.left + corner.dx * imageRect.width,
        imageRect.top + corner.dy * imageRect.height,
      );
    }
    polygon.close();
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(imageRect)
      ..addPath(polygon, Offset.zero);
    canvas.drawPath(outside, Paint()..color = const Color(0x99000000));
    canvas.drawPath(
      polygon,
      Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_EdgeOverlayPainter oldDelegate) =>
      oldDelegate.imageRect != imageRect || oldDelegate.corners != corners;
}
