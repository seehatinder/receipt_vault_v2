import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_vault_v2/app/theme.dart';

class FullPictureViewer extends StatefulWidget {
  const FullPictureViewer({
    required this.imageBytes,
    this.title = 'View Picture',
    this.onFrameAdjust,
    this.onChangePhoto,
    super.key,
  });

  final Uint8List imageBytes;
  final String title;
  final VoidCallback? onFrameAdjust;
  final VoidCallback? onChangePhoto;

  static Future<void> show(
    BuildContext context, {
    required Uint8List imageBytes,
    String title = 'View Picture',
    VoidCallback? onFrameAdjust,
    VoidCallback? onChangePhoto,
  }) {
    return showDialog<void>(
      context: context,
      useSafeArea: true,
      builder: (context) => FullPictureViewer(
        imageBytes: imageBytes,
        title: title,
        onFrameAdjust: onFrameAdjust,
        onChangePhoto: onChangePhoto,
      ),
    );
  }

  @override
  State<FullPictureViewer> createState() => _FullPictureViewerState();
}

class _FullPictureViewerState extends State<FullPictureViewer> {
  final TransformationController _transformController =
      TransformationController();
  double _zoomLevel = 1.0;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_onTransformChanged);
  }

  void _onTransformChanged() {
    final scale = _transformController.value.getMaxScaleOnAxis();
    if ((scale - _zoomLevel).abs() > 0.01 && mounted) {
      setState(() => _zoomLevel = scale.clamp(1.0, 5.0));
    }
  }

  void _setZoomLevel(double newScale) {
    final clamped = newScale.clamp(1.0, 5.0);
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

  void _toggleDoubleTapZoom(Offset focalPoint) {
    final scale = _transformController.value.getMaxScaleOnAxis();
    if (scale > 1.05) {
      _resetZoom();
    } else {
      _setZoomLevel(2.5);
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
          title: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          leading: IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
          actions: [
            if (widget.onFrameAdjust != null)
              IconButton(
                tooltip: 'Adjust Framing',
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onFrameAdjust!();
                },
                icon: const Icon(Icons.crop_rotate_rounded),
              ),
            if (widget.onChangePhoto != null)
              IconButton(
                tooltip: 'Change Photo',
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onChangePhoto!();
                },
                icon: const Icon(Icons.photo_camera_rounded),
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: LayoutBuilder(
                    builder: (context, constraints) => Listener(
                      onPointerSignal: (event) {
                        if (event is PointerScrollEvent) {
                          final delta = event.scrollDelta.dy < 0 ? 1.15 : 0.85;
                          _setZoomLevel(_zoomLevel * delta);
                        }
                      },
                      child: GestureDetector(
                        onDoubleTapDown: (details) =>
                            _toggleDoubleTapZoom(details.localPosition),
                        child: InteractiveViewer(
                          transformationController: _transformController,
                          minScale: 1.0,
                          maxScale: 5.0,
                          panEnabled: true,
                          scaleEnabled: true,
                          boundaryMargin: const EdgeInsets.all(120),
                          child: SizedBox(
                            width: constraints.maxWidth,
                            height: constraints.maxHeight,
                            child: Image.memory(
                              widget.imageBytes,
                              fit: BoxFit.contain,
                              errorBuilder: (context, error, stackTrace) =>
                                  const Center(
                                child: Text('Could not display picture.'),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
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
                        max: 5.0,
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
