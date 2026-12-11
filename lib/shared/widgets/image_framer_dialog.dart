import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_vault_v2/app/theme.dart';

class ImageFramerDialog extends StatefulWidget {
  const ImageFramerDialog({
    required this.imageBytes,
    this.isCircular = false,
    this.aspectRatio = 1.0,
    this.title = 'Adjust Image Framing',
    super.key,
  });

  final Uint8List imageBytes;
  final bool isCircular;
  final double aspectRatio;
  final String title;

  static Future<Uint8List?> show(
    BuildContext context, {
    required Uint8List imageBytes,
    bool isCircular = false,
    double aspectRatio = 1.0,
    String title = 'Adjust Image Framing',
  }) {
    return showDialog<Uint8List>(
      context: context,
      useSafeArea: true,
      barrierDismissible: false,
      builder: (context) => ImageFramerDialog(
        imageBytes: imageBytes,
        isCircular: isCircular,
        aspectRatio: aspectRatio,
        title: title,
      ),
    );
  }

  @override
  State<ImageFramerDialog> createState() => _ImageFramerDialogState();
}

class _ImageFramerDialogState extends State<ImageFramerDialog> {
  final GlobalKey _repaintKey = GlobalKey();
  final TransformationController _transformController =
      TransformationController();
  double _zoomLevel = 1.0;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_onTransformChanged);
  }

  void _onTransformChanged() {
    final scale = _transformController.value.getMaxScaleOnAxis();
    if ((scale - _zoomLevel).abs() > 0.01 && mounted) {
      setState(() => _zoomLevel = scale.clamp(1.0, 4.0));
    }
  }

  void _setZoomLevel(double newScale) {
    final clamped = newScale.clamp(1.0, 4.0);
    final currentScale = _transformController.value.getMaxScaleOnAxis();
    if (currentScale == clamped) return;

    final factor = clamped / currentScale;
    _transformController.value = _transformController.value.clone()
      ..scaleByDouble(factor, factor, 1, 1);
    setState(() => _zoomLevel = clamped);
  }

  void _resetZoom() {
    _transformController.value = Matrix4.identity();
    setState(() => _zoomLevel = 1.0);
  }

  Future<void> _exportFramedImage() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final boundary = _repaintKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('Could not capture viewport frame.');

      final uiImage = await boundary.toImage(pixelRatio: 2.0);
      final byteData =
          await uiImage.toByteData(format: ui.ImageByteFormat.png);
      final croppedBytes = byteData?.buffer.asUint8List();

      if (croppedBytes == null || croppedBytes.isEmpty) {
        throw StateError('Could not encode framed image.');
      }

      if (mounted) Navigator.of(context).pop(croppedBytes);
    } catch (error) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Could not save framed image: $error')),
          );
      }
    }
  }

  @override
  void dispose() {
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      child: Scaffold(
        backgroundColor: AppColors.appSurface,
        appBar: AppBar(
          title: Text(widget.title),
          leading: IconButton(
            tooltip: 'Cancel',
            onPressed: _isSaving ? null : () => Navigator.of(context).pop(null),
            icon: const Icon(Icons.close_rounded),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                onPressed: _isSaving ? null : _exportFramedImage,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: _isSaving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.onPrimary,
                        ),
                      )
                    : const Icon(Icons.check_rounded, size: 18),
                label: const Text(
                  'Save Frame',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final size = math.min(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      final frameWidth = size * 0.85;
                      final frameHeight = widget.isCircular
                          ? frameWidth
                          : frameWidth / widget.aspectRatio;

                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          RepaintBoundary(
                            key: _repaintKey,
                            child: ClipPath(
                              clipper: widget.isCircular
                                  ? const _CircleClipper()
                                  : null,
                              child: Container(
                                width: frameWidth,
                                height: frameHeight,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: widget.isCircular
                                      ? null
                                      : BorderRadius.circular(14),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InteractiveViewer(
                                  transformationController:
                                      _transformController,
                                  minScale: 1.0,
                                  maxScale: 4.0,
                                  boundaryMargin: const EdgeInsets.all(240),
                                  child: Image.memory(
                                    widget.imageBytes,
                                    fit: BoxFit.contain,
                                    errorBuilder: (context, error, stack) =>
                                        const Center(
                                          child: Icon(Icons.broken_image),
                                        ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          IgnorePointer(
                            child: Container(
                              width: frameWidth,
                              height: frameHeight,
                              decoration: BoxDecoration(
                                shape: widget.isCircular
                                    ? BoxShape.circle
                                    : BoxShape.rectangle,
                                borderRadius: widget.isCircular
                                    ? null
                                    : BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppColors.primary,
                                  width: 2.5,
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
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: const BoxDecoration(
                color: AppColors.card,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    const Icon(
                      Icons.zoom_in_rounded,
                      size: 20,
                      color: AppColors.mutedText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Slider(
                        value: _zoomLevel,
                        min: 1.0,
                        max: 4.0,
                        activeColor: AppColors.primary,
                        inactiveColor: AppColors.border,
                        onChanged: _setZoomLevel,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_zoomLevel.toStringAsFixed(1)}x',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: _resetZoom,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.onPrimary,
                        side: const BorderSide(color: AppColors.border),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.restart_alt_rounded, size: 16),
                      label: const Text('Reset', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CircleClipper extends CustomClipper<Path> {
  const _CircleClipper();

  @override
  Path getClip(Size size) {
    return Path()
      ..addOval(
        Rect.fromLTWH(0, 0, size.width, size.height),
      );
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
