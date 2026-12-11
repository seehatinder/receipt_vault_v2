import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';

class ReceiptFullscreenViewer extends StatefulWidget {
  const ReceiptFullscreenViewer({required this.attachment, super.key});

  final ReceiptAttachment attachment;

  @override
  State<ReceiptFullscreenViewer> createState() =>
      _ReceiptFullscreenViewerState();
}

class _ReceiptFullscreenViewerState extends State<ReceiptFullscreenViewer> {
  final TransformationController _imageController = TransformationController();

  bool get _isPdf =>
      widget.attachment.mimeType == 'application/pdf' ||
      widget.attachment.fileName.toLowerCase().endsWith('.pdf');

  void _zoomImage(double factor, Offset focalPoint) {
    final scale = _imageController.value.getMaxScaleOnAxis();
    final nextScale = (scale * factor).clamp(1.0, 5.0).toDouble();
    _imageController.value = _imageController.value.clone()
      ..translateByDouble(focalPoint.dx, focalPoint.dy, 0, 1)
      ..scaleByDouble(nextScale / scale, nextScale / scale, 1, 1)
      ..translateByDouble(-focalPoint.dx, -focalPoint.dy, 0, 1);
  }

  @override
  void dispose() {
    _imageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    child: Scaffold(
      backgroundColor: AppColors.appSurface,
      appBar: AppBar(
        title: Text(
          widget.attachment.fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (!_isPdf)
            IconButton(
              tooltip: 'Reset zoom',
              onPressed: () {
                _imageController.value = Matrix4.identity();
              },
              icon: const Icon(Icons.zoom_out_map_rounded),
            ),
          IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.appSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: _isPdf
              ? SfPdfViewer.memory(
                  widget.attachment.fileBytes,
                  enableDoubleTapZooming: true,
                  enableTextSelection: true,
                  maxZoomLevel: 5,
                )
              : LayoutBuilder(
                  builder: (context, constraints) => Listener(
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        _zoomImage(
                          event.scrollDelta.dy < 0 ? 1.12 : 1 / 1.12,
                          event.localPosition,
                        );
                      }
                    },
                    child: GestureDetector(
                      onDoubleTap: () {
                        final scale = _imageController.value
                            .getMaxScaleOnAxis();
                        final factor = scale > 1.01 ? 1 / scale : 2.5 / scale;
                        _zoomImage(
                          factor,
                          Offset(
                            constraints.maxWidth / 2,
                            constraints.maxHeight / 2,
                          ),
                        );
                      },
                      child: InteractiveViewer(
                        transformationController: _imageController,
                        minScale: 1,
                        maxScale: 5,
                        panEnabled: true,
                        scaleEnabled: true,
                        trackpadScrollCausesScale: true,
                        boundaryMargin: const EdgeInsets.all(60),
                        child: SizedBox(
                          width: constraints.maxWidth,
                          height: constraints.maxHeight,
                          child: Image.memory(
                            widget.attachment.fileBytes,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) =>
                                const Center(
                                  child: Text(
                                    'Could not display this receipt image.',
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
    ),
  );
}
