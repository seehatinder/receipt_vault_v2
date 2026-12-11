import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:receipt_vault_v2/app/theme.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/data/services/receipt_edge_crop_service.dart';
import 'package:receipt_vault_v2/data/services/receipt_ocr_service.dart';
import 'package:receipt_vault_v2/features/receipts/presentation/receipt_edge_adjust_page.dart';
import 'package:receipt_vault_v2/features/receipts/presentation/save_receipt_modal.dart';

class ReceiptCapturePage extends ConsumerStatefulWidget {
  const ReceiptCapturePage({super.key});

  @override
  ConsumerState<ReceiptCapturePage> createState() => _ReceiptCapturePageState();
}

enum _CaptureMode { single, multiple }

class _ReceiptCapturePageState extends ConsumerState<ReceiptCapturePage>
    with WidgetsBindingObserver {
  final _picker = ImagePicker();
  final List<XFile> _capturedFiles = [];
  final List<Uint8List> _capturedSegments = [];
  CameraController? _cameraController;
  String? _cameraError;
  FlashMode _flashMode = FlashMode.off;
  bool _processing = false;
  bool _isCapturing = false;
  bool _cameraInitializing = false;
  bool _autoCrop = true;
  bool _isAnalyzingFrame = false;
  DateTime _lastFrameAnalyzedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastLiveEdgeAt = DateTime.fromMillisecondsSinceEpoch(0);
  List<Offset>? _liveCorners;
  _CaptureMode _captureMode = _CaptureMode.single;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initializeCamera());
  }

  Future<void> _initializeCamera() async {
    if (_cameraInitializing) return;
    _cameraInitializing = true;
    CameraController? controller;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('NoCamera', 'No camera is available.');
      }
      final description = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      controller = CameraController(
        description,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      final previous = _cameraController;
      setState(() {
        _cameraController = controller;
        _cameraError = null;
        _flashMode = FlashMode.off;
      });
      if (previous != null) await _disposeCamera(previous);
      if (_autoCrop) await _startLiveEdgeStream(controller);
    } catch (error) {
      if (controller != null) await controller.dispose();
      if (!mounted) return;
      setState(() {
        _cameraController = null;
        _cameraError = error.toString();
      });
    } finally {
      _cameraInitializing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      final controller = _cameraController;
      _cameraController = null;
      if (mounted) setState(() {});
      if (controller != null) unawaited(_disposeCamera(controller));
    } else if (state == AppLifecycleState.resumed &&
        _cameraController == null) {
      unawaited(_initializeCamera());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final controller = _cameraController;
    _cameraController = null;
    if (controller != null) unawaited(_disposeCamera(controller));
    super.dispose();
  }

  Future<void> _disposeCamera(CameraController controller) async {
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (error) {
      debugPrint('Could not stop camera image stream during cleanup: $error');
    }
    await controller.dispose();
  }

  Future<void> _startLiveEdgeStream([CameraController? target]) async {
    if (kIsWeb || !_autoCrop) return;
    final controller = target ?? _cameraController;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.isStreamingImages) {
      return;
    }
    try {
      await controller.startImageStream(_analyzeLiveFrame);
    } catch (error) {
      if (mounted) {
        _showError('Live edge detection is unavailable: $error');
      }
    }
  }

  Future<void> _stopLiveEdgeStream([CameraController? target]) async {
    final controller = target ?? _cameraController;
    if (controller != null && controller.value.isStreamingImages) {
      try {
        await controller.stopImageStream();
      } catch (error) {
        if (mounted) _showError('Could not pause live edge detection: $error');
      }
    }
    _isAnalyzingFrame = false;
    _lastFrameAnalyzedAt = DateTime.fromMillisecondsSinceEpoch(0);
    if (mounted) setState(() => _liveCorners = null);
  }

  void _analyzeLiveFrame(CameraImage image) {
    final now = DateTime.now();
    if (!_autoCrop ||
        _isAnalyzingFrame ||
        now.difference(_lastFrameAnalyzedAt).inMilliseconds < 400) {
      return;
    }
    _isAnalyzingFrame = true;
    _lastFrameAnalyzedAt = now;
    try {
      final controller = _cameraController;
      if (controller == null || !controller.value.isInitialized) return;
      final deviceDegrees = switch (controller.value.deviceOrientation) {
        DeviceOrientation.portraitUp => 0,
        DeviceOrientation.landscapeLeft => 90,
        DeviceOrientation.portraitDown => 180,
        DeviceOrientation.landscapeRight => 270,
      };
      final rotation =
          (controller.description.sensorOrientation - deviceDegrees + 360) %
          360;
      final detected = const ReceiptEdgeCropService().detectLiveBoundsFromLuma(
        image,
        rotationDegrees: rotation,
      );
      if (detected == null) {
        if (_liveCorners != null &&
            now.difference(_lastLiveEdgeAt).inMilliseconds > 1200 &&
            mounted) {
          setState(() => _liveCorners = null);
        }
        return;
      }
      _lastLiveEdgeAt = now;
      final previous = _liveCorners;
      final smoothed = previous == null || previous.length != detected.length
          ? detected
          : List<Offset>.generate(
              4,
              (index) => Offset.lerp(previous[index], detected[index], 0.35)!,
              growable: false,
            );
      if (mounted) setState(() => _liveCorners = smoothed);
    } catch (error) {
      if (mounted) _showError('Could not analyze camera frame: $error');
    } finally {
      _isAnalyzingFrame = false;
    }
  }

  Future<void> _setAutoCrop(bool enabled) async {
    if (_autoCrop == enabled) return;
    setState(() => _autoCrop = enabled);
    if (enabled) {
      await _startLiveEdgeStream();
    } else {
      await _stopLiveEdgeStream();
    }
  }

  Future<void> _ensureCameraReadyAndStream() async {
    if (!mounted) return;
    var controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) {
      await _initializeCamera();
      while (mounted && _cameraInitializing) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      controller = _cameraController;
    }
    if (mounted && controller != null && _autoCrop) {
      await _startLiveEdgeStream(controller);
    }
  }

  Future<void> _leaveCapture() async {
    await _stopLiveEdgeStream();
    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      context.go('/dashboard');
    }
  }

  Future<XFile?> _takePicture() async {
    final controller = _cameraController;
    if (controller != null && controller.value.isInitialized) {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
        _isAnalyzingFrame = false;
      }
      return controller.takePicture();
    }
    return _picker.pickImage(source: ImageSource.camera);
  }

  Future<void> _captureSinglePicture() async {
    if (_processing || _isCapturing) return;
    setState(() => _captureMode = _CaptureMode.single);
    setState(() => _isCapturing = true);
    try {
      XFile? image;
      try {
        image = await _takePicture();
      } catch (_) {
        image = await _picker.pickImage(source: ImageSource.camera);
      }
      if (image == null) return;
      if (_autoCrop) {
        final bytes = await image.readAsBytes();
        final cropped = await _adjustCapturedImage(bytes);
        if (cropped == null) return;
        await _processImages(
          [
            XFile.fromData(
              cropped,
              name: 'receipt-cropped.jpg',
              mimeType: 'image/jpeg',
            ),
          ],
          sourceType: 'camera',
          imageBytes: [cropped],
        );
      } else {
        await _processImages([image], sourceType: 'camera');
      }
    } catch (error) {
      _showError('Could not open camera: $error');
    } finally {
      if (mounted) setState(() => _isCapturing = false);
      await _ensureCameraReadyAndStream();
    }
  }

  Future<void> _captureMultiplePicture() async {
    if (_processing || _isCapturing) return;
    if (_capturedSegments.length >= 4) {
      _showError('Maximum 4 pictures reached. Tap Done to continue.');
      return;
    }
    setState(() => _captureMode = _CaptureMode.multiple);
    setState(() => _isCapturing = true);
    try {
      XFile? image;
      try {
        image = await _takePicture();
      } catch (_) {
        image = await _picker.pickImage(source: ImageSource.camera);
      }
      if (image == null) return;
      final selectedImage = image;
      var bytes = await selectedImage.readAsBytes();
      if (bytes.isEmpty) throw StateError('The picture could not be read.');
      if (_autoCrop) {
        final cropped = await _adjustCapturedImage(bytes);
        if (cropped == null) return;
        bytes = cropped;
      }
      if (!mounted) return;
      setState(() {
        _capturedFiles.add(
          XFile.fromData(
            bytes,
            name: 'receipt-segment-${_capturedSegments.length + 1}.jpg',
            mimeType: 'image/jpeg',
          ),
        );
        _capturedSegments.add(bytes);
      });
    } catch (error) {
      _showError('Could not open camera: $error');
    } finally {
      if (mounted) setState(() => _isCapturing = false);
      await _ensureCameraReadyAndStream();
    }
  }

  Future<Uint8List?> _adjustCapturedImage(Uint8List bytes) async {
    final service = const ReceiptEdgeCropService();
    final corners = await service.detectReceiptBounds(bytes);
    if (!mounted) return null;
    return Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        builder: (_) =>
            ReceiptEdgeAdjustPage(imageBytes: bytes, initialCorners: corners),
      ),
    );
  }

  void _removePicture(int index) {
    setState(() {
      _capturedFiles.removeAt(index);
      _capturedSegments.removeAt(index);
      if (_capturedSegments.isEmpty) _captureMode = _CaptureMode.single;
    });
  }

  Future<void> _pickGalleryPicture() async {
    try {
      final image = await _picker.pickImage(source: ImageSource.gallery);
      if (image == null) return;
      await _processImages([image], sourceType: 'photo');
    } catch (error) {
      _showError('Could not select receipt photo: $error');
    }
  }

  Future<void> _processImages(
    List<XFile> files, {
    required String sourceType,
    List<Uint8List>? imageBytes,
  }) async {
    setState(() {
      _processing = true;
    });
    try {
      final result =
          await ReceiptOcrService(
            merchantLogoService: ref.read(merchantLogoServiceProvider),
          ).processImageSegments(
            files,
            sourceType: sourceType,
            isLongStitch: files.length > 1,
            imageBytes: imageBytes,
          );
      if (mounted) await _showReview(result);
    } catch (error) {
      _showError('Could not read receipt: $error');
    } finally {
      _resetCaptureState();
    }
  }

  Future<void> _scanAndContinue() async {
    if (_capturedFiles.isEmpty || _captureMode != _CaptureMode.multiple) {
      _showError('Capture at least one picture first.');
      return;
    }
    await _processImages(
      List<XFile>.of(_capturedFiles),
      sourceType: 'camera',
      imageBytes: List<Uint8List>.of(_capturedSegments),
    );
  }

  Future<void> _toggleFlash() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    final nextMode = switch (_flashMode) {
      FlashMode.auto => FlashMode.off,
      FlashMode.off => FlashMode.torch,
      _ => FlashMode.auto,
    };
    try {
      await controller.setFlashMode(nextMode);
      if (mounted) setState(() => _flashMode = nextMode);
    } catch (error) {
      _showError('Flash is unavailable: $error');
    }
  }

  Future<void> _pickPdf() async {
    var startedProcessing = false;
    try {
      final selectedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      if (selectedFiles.isEmpty) return;
      final file = selectedFiles.first;
      if (!mounted) return;
      setState(() {
        _processing = true;
        _capturedFiles.clear();
        _capturedSegments.clear();
      });
      startedProcessing = true;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        throw StateError('The selected PDF could not be read.');
      }
      final result = await const ReceiptOcrService().processPdfBytes(
        bytes: bytes,
        fileName: file.name,
      );
      if (mounted) await _showReview(result);
    } catch (error) {
      _showError('Could not extract PDF invoice: $error');
    } finally {
      if (startedProcessing) _resetCaptureState();
    }
  }

  Future<void> _showReview(ReceiptCaptureResult result) async {
    final receiptId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      builder: (context) => SaveReceiptModal(result: result),
    );
    if (receiptId != null && mounted) {
      context.push('/receipts/$receiptId');
    }
  }

  void _resetCaptureState() {
    if (!mounted) return;
    setState(() {
      _processing = false;
      _capturedFiles.clear();
      _capturedSegments.clear();
      _captureMode = _CaptureMode.single;
    });
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_leaveCapture());
      },
      child: Scaffold(
        backgroundColor: AppColors.appSurface,
        appBar: AppBar(
          title: const Text('Capture receipt'),
          leading: IconButton(
            tooltip: 'Back',
            onPressed: _leaveCapture,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 15,
                      color: AppColors.darkGoldText,
                    ),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Auto Logo Detection: ACTIVE',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.darkGoldText,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _buildCameraPreview(),
                        if (_liveCorners == null)
                          const IgnorePointer(
                            child: CustomPaint(painter: _ReceiptGuidePainter()),
                          )
                        else
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _LiveEdgePainter(
                                  corners: _liveCorners!,
                                  previewAspectRatio: _previewAspectRatio,
                                ),
                              ),
                            ),
                          ),
                        if (_liveCorners == null)
                          Positioned.fill(
                            child: LayoutBuilder(
                              builder: (context, constraints) => Align(
                                alignment: Alignment.topCenter,
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    top: constraints.maxHeight * 0.1,
                                  ),
                                  child: const IgnorePointer(
                                    child: _LogoAreaLabel(),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (!kIsWeb &&
                            _cameraController?.value.isInitialized == true)
                          Positioned(
                            top: 10,
                            right: 10,
                            child: Material(
                              color: AppColors.card.withValues(alpha: 0.88),
                              shape: const CircleBorder(),
                              child: IconButton(
                                tooltip: 'Flash: ${_flashMode.name}',
                                onPressed: _processing ? null : _toggleFlash,
                                icon: Icon(_flashIcon),
                                color: AppColors.onPrimary,
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          ),
                        if (_cameraController == null && !_processing)
                          _CameraFallback(
                            error: _cameraError,
                            onRetry: _initializeCamera,
                          ),
                        if (_capturedSegments.isEmpty && !_processing)
                          const Positioned(
                            left: 12,
                            right: 12,
                            bottom: 12,
                            child: Center(child: _HelperHint()),
                          ),
                        if (_capturedSegments.isNotEmpty &&
                            _captureMode == _CaptureMode.multiple)
                          Positioned(
                            left: 8,
                            right: 8,
                            bottom: 8,
                            child: _InlineThumbnailStrip(
                              segments: _capturedSegments,
                              onRemove: _processing ? null : _removePicture,
                              onDone: _processing ? null : _scanAndContinue,
                            ),
                          ),
                        if (_processing)
                          ColoredBox(
                            color: AppColors.card.withValues(alpha: 0.88),
                            child: const Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(),
                                  SizedBox(height: 12),
                                  Text('Reading text on your device...'),
                                ],
                              ),
                            ),
                          ),
                        Positioned(
                          top: 10,
                          left: 10,
                          child: _AutoCropToggle(
                            enabled: _autoCrop,
                            onChanged: _processing || _isCapturing
                                ? null
                                : _setAutoCrop,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Container(
              decoration: const BoxDecoration(
                color: AppColors.card,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      Expanded(
                        child: _CaptureAction(
                          label: 'Single',
                          icon: Icons.camera_alt_rounded,
                          primary: true,
                          selected: _captureMode == _CaptureMode.single,
                          onPressed: _processing || _isCapturing
                              ? null
                              : _captureSinglePicture,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _CaptureAction(
                          label: 'Multiple',
                          icon: Icons.photo_camera_back_outlined,
                          softGold: true,
                          selected: _captureMode == _CaptureMode.multiple,
                          badge: '${_capturedSegments.length}/4',
                          onPressed: _processing || _isCapturing
                              ? null
                              : _captureMultiplePicture,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _CaptureAction(
                          label: 'Gallery',
                          icon: Icons.photo_library_outlined,
                          onPressed: _processing || _isCapturing
                              ? null
                              : _pickGalleryPicture,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _CaptureAction(
                          label: 'PDF / Invoice',
                          icon: Icons.picture_as_pdf_outlined,
                          onPressed: _processing || _isCapturing
                              ? null
                              : _pickPdf,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  double get _previewAspectRatio {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return 1;
    final isPortrait =
        MediaQuery.orientationOf(context) == Orientation.portrait;
    return isPortrait
        ? 1 / controller.value.aspectRatio
        : controller.value.aspectRatio;
  }

  IconData get _flashIcon => switch (_flashMode) {
    FlashMode.auto => Icons.flash_auto_rounded,
    FlashMode.off => Icons.flash_off_rounded,
    _ => Icons.flash_on_rounded,
  };

  Widget _buildCameraPreview() {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) {
      return const ColoredBox(color: Color(0xFFF3F4F6));
    }
    final previewSize = controller.value.previewSize;
    if (previewSize == null) return CameraPreview(controller);
    final isPortrait =
        MediaQuery.orientationOf(context) == Orientation.portrait;
    final previewAspectRatio = isPortrait
        ? 1 / controller.value.aspectRatio
        : controller.value.aspectRatio;
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: 1000 * previewAspectRatio,
        height: 1000,
        child: CameraPreview(controller),
      ),
    );
  }
}

class _CaptureAction extends StatelessWidget {
  const _CaptureAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = false,
    this.softGold = false,
    this.selected = false,
    this.badge,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;
  final bool softGold;
  final bool selected;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final backgroundColor = primary
        ? (selected ? AppColors.primary : const Color(0xFFF3F4F6))
        : softGold
        ? AppColors.softGoldSurface
        : const Color(0xFFF3F4F6);
    final borderColor = primary
        ? (selected ? AppColors.primary : AppColors.border)
        : softGold
        ? (selected ? AppColors.primary : AppColors.primaryContainer)
        : AppColors.border;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 82,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: backgroundColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderColor),
                      ),
                      alignment: Alignment.center,
                      child: Icon(icon, size: 22, color: AppColors.onPrimary),
                    ),
                    if (badge != null)
                      Positioned(
                        right: -9,
                        top: -7,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppColors.card,
                            border: Border.all(color: AppColors.border),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            child: Text(
                              badge!,
                              style: const TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: selected
                          ? AppColors.darkGoldText
                          : AppColors.onPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InlineThumbnailStrip extends StatelessWidget {
  const _InlineThumbnailStrip({
    required this.segments,
    required this.onRemove,
    required this.onDone,
  });

  final List<Uint8List> segments;
  final ValueChanged<int>? onRemove;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final thumbnailSize = ((constraints.maxWidth - 108) / 4).clamp(
        28.0,
        48.0,
      );
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: AppColors.card.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            for (var index = 0; index < segments.length; index++) ...[
              if (index > 0) const SizedBox(width: 4),
              SizedBox(
                width: thumbnailSize,
                height: thumbnailSize,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: AppColors.primary),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Image.memory(
                            segments[index],
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: -5,
                      top: -5,
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: IconButton(
                          tooltip: 'Remove picture',
                          padding: EdgeInsets.zero,
                          onPressed: onRemove == null
                              ? null
                              : () => onRemove!(index),
                          style: IconButton.styleFrom(
                            backgroundColor: AppColors.card,
                            foregroundColor: AppColors.onPrimary,
                            side: const BorderSide(color: AppColors.border),
                          ),
                          icon: const Icon(Icons.close_rounded, size: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(width: 6),
            SizedBox(
              width: 72,
              child: FilledButton.icon(
                onPressed: onDone,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(72, 38),
                ),
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text('Done', maxLines: 1),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _CameraFallback extends StatelessWidget {
  const _CameraFallback({required this.error, required this.onRetry});

  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFFF3F4F6),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.no_photography_outlined,
              size: 42,
              color: AppColors.mutedText,
            ),
            const SizedBox(height: 10),
            Text(
              error == null
                  ? 'Camera preview unavailable'
                  : 'Camera unavailable',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Gallery and PDF capture are still available.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.mutedText),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry Camera'),
            ),
          ],
        ),
      ),
    ),
  );
}

class _HelperHint extends StatelessWidget {
  const _HelperHint();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.card.withValues(alpha: 0.88),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.border),
    ),
    child: const Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Text(
        'Keep receipt inside frame',
        style: TextStyle(
          color: AppColors.onPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

class _AutoCropToggle extends StatelessWidget {
  const _AutoCropToggle({required this.enabled, required this.onChanged});

  final bool enabled;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Material(
    color: enabled ? AppColors.primaryContainer : const Color(0xFFF3F4F6),
    borderRadius: BorderRadius.circular(999),
    child: InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!enabled),
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.crop_free_rounded,
              size: 15,
              color: enabled ? const Color(0xFF92400E) : AppColors.mutedText,
            ),
            const SizedBox(width: 5),
            Text(
              'Auto-Crop',
              style: TextStyle(
                color: enabled ? const Color(0xFF92400E) : AppColors.mutedText,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 5),
            Icon(
              enabled ? Icons.toggle_on_rounded : Icons.toggle_off_rounded,
              size: 18,
              color: enabled ? const Color(0xFF92400E) : AppColors.mutedText,
            ),
          ],
        ),
      ),
    ),
  );
}

class _ReceiptGuidePainter extends CustomPainter {
  const _ReceiptGuidePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final receiptRect = Rect.fromLTWH(
      size.width * 0.08,
      size.height * 0.06,
      size.width * 0.84,
      size.height * 0.88,
    );
    final borderPaint = Paint()
      ..color = AppColors.primary.withValues(alpha: 0.78)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(
      RRect.fromRectAndRadius(receiptRect, const Radius.circular(14)),
      borderPaint,
    );

    final cornerPaint = Paint()
      ..color = AppColors.primary
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final cornerLength = (size.width * 0.07).clamp(18.0, 30.0);
    final corners = <(Offset, Offset, Offset)>[
      (
        receiptRect.topLeft,
        Offset(receiptRect.left + cornerLength, receiptRect.top),
        Offset(receiptRect.left, receiptRect.top + cornerLength),
      ),
      (
        receiptRect.topRight,
        Offset(receiptRect.right - cornerLength, receiptRect.top),
        Offset(receiptRect.right, receiptRect.top + cornerLength),
      ),
      (
        receiptRect.bottomLeft,
        Offset(receiptRect.left + cornerLength, receiptRect.bottom),
        Offset(receiptRect.left, receiptRect.bottom - cornerLength),
      ),
      (
        receiptRect.bottomRight,
        Offset(receiptRect.right - cornerLength, receiptRect.bottom),
        Offset(receiptRect.right, receiptRect.bottom - cornerLength),
      ),
    ];
    for (final (corner, horizontal, vertical) in corners) {
      canvas.drawLine(corner, horizontal, cornerPaint);
      canvas.drawLine(corner, vertical, cornerPaint);
    }

    final logoRect = Rect.fromLTWH(
      receiptRect.left + 12,
      receiptRect.top + 10,
      receiptRect.width - 24,
      receiptRect.height * 0.22,
    );
    final dashedPaint = Paint()
      ..color = AppColors.primary.withValues(alpha: 0.95)
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;
    final dashedPath = Path()
      ..addRRect(RRect.fromRectAndRadius(logoRect, const Radius.circular(10)));
    for (final metric in dashedPath.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + 7).clamp(0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(distance, end), dashedPaint);
        distance += 12;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _LiveEdgePainter extends CustomPainter {
  const _LiveEdgePainter({
    required this.corners,
    required this.previewAspectRatio,
  });

  final List<Offset> corners;
  final double previewAspectRatio;

  @override
  void paint(Canvas canvas, Size size) {
    if (corners.length != 4 || previewAspectRatio <= 0) return;
    final scale = math.max(size.width / previewAspectRatio, size.height);
    final imageWidth = previewAspectRatio * scale;
    final imageHeight = scale;
    final offsetX = (size.width - imageWidth) / 2;
    final offsetY = (size.height - imageHeight) / 2;
    final points = corners
        .map(
          (point) => Offset(
            offsetX + point.dx * imageWidth,
            offsetY + point.dy * imageHeight,
          ),
        )
        .toList(growable: false);
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.primary.withValues(alpha: 0.12)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_LiveEdgePainter oldDelegate) =>
      oldDelegate.corners != corners ||
      oldDelegate.previewAspectRatio != previewAspectRatio;
}

class _LogoAreaLabel extends StatelessWidget {
  const _LogoAreaLabel();

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.primaryContainer,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primaryContainer),
      ),
      child: const Text(
        'Align Store Logo Here',
        style: TextStyle(
          color: AppColors.darkGoldText,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
