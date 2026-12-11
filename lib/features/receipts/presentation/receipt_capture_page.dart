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
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/providers.dart';
import 'package:receipt_vault_v2/data/services/ai_receipt_service.dart';
import 'package:receipt_vault_v2/data/services/receipt_edge_crop_service.dart';
import 'package:receipt_vault_v2/data/services/receipt_ocr_service.dart';
import 'package:receipt_vault_v2/features/receipts/presentation/receipt_edge_adjust_page.dart';
import 'package:receipt_vault_v2/features/receipts/presentation/save_receipt_modal.dart';
import 'package:receipt_vault_v2/features/settings/presentation/settings_drawer.dart';
import 'package:uuid/uuid.dart';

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
  bool _autoSave = false;
  bool _multiScan = false;
  bool _aiScan = true;
  bool _isBusiness = false;
  bool _isAnalyzingFrame = false;
  DateTime _lastFrameAnalyzedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastLiveEdgeAt = DateTime.fromMillisecondsSinceEpoch(0);
  List<Offset>? _liveCorners;
  int? _autoCaptureSecondsRemaining;
  Timer? _autoCaptureTimer;
  _CaptureMode _captureMode = _CaptureMode.single;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final autoSaveVal = ref.read(autoSaveReceiptProvider).valueOrNull ?? false;
      final multiScanVal = ref.read(multiReceiptScanProvider).valueOrNull ?? false;
      final isBizVal = ref.read(settingsPreferencesProvider).businessExpense;
      setState(() {
        _autoSave = autoSaveVal;
        _multiScan = multiScanVal;
        _isBusiness = isBizVal;
      });
    });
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
      _cancelAutoCaptureTimer();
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
    _cancelAutoCaptureTimer();
    WidgetsBinding.instance.removeObserver(this);
    final controller = _cameraController;
    _cameraController = null;
    if (controller != null) unawaited(_disposeCamera(controller));
    super.dispose();
  }

  Future<void> _disposeCamera(CameraController controller) async {
    _cancelAutoCaptureTimer();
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
    _cancelAutoCaptureTimer();
    final controller = target ?? _cameraController;
    if (controller != null && controller.value.isInitialized && controller.value.isStreamingImages) {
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

  void _startAutoCaptureCountdownIfNeeded() {
    if (_autoCaptureTimer != null || _isCapturing || _processing) return;
    if (_captureMode == _CaptureMode.multiple && _capturedSegments.length >= 4) {
      return;
    }
    if (mounted) {
      setState(() {
        _autoCaptureSecondsRemaining = 3;
      });
    }
    _autoCaptureTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final current = _autoCaptureSecondsRemaining;
      if (current == null || current <= 1) {
        timer.cancel();
        _autoCaptureTimer = null;
        if (mounted) {
          setState(() {
            _autoCaptureSecondsRemaining = null;
          });
        }
        _triggerAutoCapture();
      } else {
        if (mounted) {
          setState(() {
            _autoCaptureSecondsRemaining = current - 1;
          });
        }
      }
    });
  }

  void _cancelAutoCaptureTimer() {
    _autoCaptureTimer?.cancel();
    _autoCaptureTimer = null;
    if (_autoCaptureSecondsRemaining != null && mounted) {
      setState(() {
        _autoCaptureSecondsRemaining = null;
      });
    }
  }

  void _triggerAutoCapture() {
    if (_isCapturing || _processing) return;
    if (_captureMode == _CaptureMode.single) {
      unawaited(_captureSinglePicture(isAutoCapture: true));
    } else if (_captureMode == _CaptureMode.multiple) {
      unawaited(_captureMultiplePicture(isAutoCapture: true));
    }
  }

  void _analyzeLiveFrame(CameraImage image) {
    final now = DateTime.now();
    if (!_autoCrop ||
        _isAnalyzingFrame ||
        _isCapturing ||
        _processing ||
        now.difference(_lastFrameAnalyzedAt).inMilliseconds < 300) {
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
        _cancelAutoCaptureTimer();
        if (_liveCorners != null &&
            now.difference(_lastLiveEdgeAt).inMilliseconds > 800 &&
            mounted) {
          setState(() => _liveCorners = null);
        }
        return;
      }

      _lastLiveEdgeAt = now;
      _startAutoCaptureCountdownIfNeeded();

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
    _cancelAutoCaptureTimer();
    setState(() => _autoCrop = enabled);
    if (enabled) {
      await _startLiveEdgeStream();
    } else {
      await _stopLiveEdgeStream();
    }
  }

  Future<void> _toggleAutoSave(bool value) async {
    setState(() => _autoSave = value);
    try {
      await ref.read(receiptRepositoryProvider).updateAutoSaveReceipt(value);
    } catch (error) {
      debugPrint('Could not update auto-save setting: $error');
    }
  }

  Future<void> _toggleMultiScan(bool value) async {
    setState(() => _multiScan = value);
    try {
      await ref.read(receiptRepositoryProvider).updateMultiReceiptScan(value);
    } catch (error) {
      debugPrint('Could not update multi-scan setting: $error');
    }
  }

  void _toggleBusiness(bool value) {
    setState(() => _isBusiness = value);
    ref.read(settingsPreferencesProvider).setBusinessExpense(value);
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
    _cancelAutoCaptureTimer();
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

  Future<Uint8List> _cropImageBytesInBackground(Uint8List bytes) async {
    if (!_autoCrop) return bytes;
    try {
      final liveCorners = _liveCorners;
      final service = const ReceiptEdgeCropService();
      if (liveCorners != null && liveCorners.length == 4) {
        try {
          return await service.cropSelectedRegion(bytes, liveCorners);
        } catch (_) {
          // Fallback
        }
      }
      final detectedCorners = await service.detectReceiptBounds(bytes);
      return await service.cropSelectedRegion(bytes, detectedCorners);
    } catch (error) {
      debugPrint('Background auto-crop fallback to uncropped: $error');
      return bytes;
    }
  }

  Future<Uint8List?> _adjustCapturedImage(Uint8List bytes) async {
    final liveCorners = _liveCorners;
    List<Offset> corners;
    if (liveCorners != null && liveCorners.length == 4) {
      corners = liveCorners;
    } else {
      final service = const ReceiptEdgeCropService();
      corners = await service.detectReceiptBounds(bytes);
    }
    if (!mounted) return null;
    return Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        builder: (_) =>
            ReceiptEdgeAdjustPage(imageBytes: bytes, initialCorners: corners),
      ),
    );
  }

  Future<void> _captureSinglePicture({bool isAutoCapture = false}) async {
    if (_processing || _isCapturing) return;
    _cancelAutoCaptureTimer();
    setState(() {
      _captureMode = _CaptureMode.single;
      _isCapturing = true;
    });
    try {
      XFile? image;
      try {
        image = await _takePicture();
      } catch (_) {
        image = await _picker.pickImage(source: ImageSource.camera);
      }
      if (image == null) return;
      var bytes = await image.readAsBytes();
      if (bytes.isEmpty) throw StateError('The picture could not be read.');

      if (_autoCrop) {
        if (isAutoCapture) {
          bytes = await _cropImageBytesInBackground(bytes);
        } else {
          final cropped = await _adjustCapturedImage(bytes);
          if (cropped == null) return;
          bytes = cropped;
        }
      }

      await _processImages(
        [
          XFile.fromData(
            bytes,
            name: 'receipt-cropped.jpg',
            mimeType: 'image/jpeg',
          ),
        ],
        sourceType: 'camera',
        imageBytes: [bytes],
      );
    } catch (error) {
      _showError('Could not capture receipt: $error');
    } finally {
      if (mounted) {
        setState(() {
          _isCapturing = false;
          _autoCaptureSecondsRemaining = null;
        });
      }
      await _ensureCameraReadyAndStream();
    }
  }

  Future<void> _captureMultiplePicture({bool isAutoCapture = false}) async {
    if (_processing || _isCapturing) return;
    _cancelAutoCaptureTimer();
    if (_capturedSegments.length >= 4) {
      _showError('Maximum 4 pictures reached. Tap Done to continue.');
      return;
    }
    setState(() {
      _captureMode = _CaptureMode.multiple;
      _isCapturing = true;
    });
    try {
      XFile? image;
      try {
        image = await _takePicture();
      } catch (_) {
        image = await _picker.pickImage(source: ImageSource.camera);
      }
      if (image == null) return;
      var bytes = await image.readAsBytes();
      if (bytes.isEmpty) throw StateError('The picture could not be read.');

      if (_autoCrop) {
        if (isAutoCapture) {
          bytes = await _cropImageBytesInBackground(bytes);
        } else {
          final cropped = await _adjustCapturedImage(bytes);
          if (cropped == null) return;
          bytes = cropped;
        }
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
      _showError('Could not capture receipt: $error');
    } finally {
      if (mounted) {
        setState(() {
          _isCapturing = false;
          _autoCaptureSecondsRemaining = null;
        });
      }
      await _ensureCameraReadyAndStream();
    }
  }

  void _removePicture(int index) {
    _cancelAutoCaptureTimer();
    setState(() {
      _capturedFiles.removeAt(index);
      _capturedSegments.removeAt(index);
      if (_capturedSegments.isEmpty) _captureMode = _CaptureMode.single;
    });
  }

  Future<void> _pickGalleryPicture() async {
    _cancelAutoCaptureTimer();
    try {
      final image = await _picker.pickImage(source: ImageSource.gallery);
      if (image == null) return;
      await _processImages([image], sourceType: 'photo');
    } catch (error) {
      _showError('Could not select receipt photo: $error');
    }
  }

  Future<void> _autoSaveResult(ReceiptCaptureResult result) async {
    final profile = ref.read(userProfileProvider).valueOrNull;
    final group = ref.read(familyGroupProvider).valueOrNull;
    final preferences = ref.read(settingsPreferencesProvider);
    final receiptId = const Uuid().v4();

    final items = <ReceiptItem>[];
    for (var index = 0; index < result.items.length; index++) {
      final item = result.items[index];
      items.add(
        ReceiptItem(
          id: const Uuid().v4(),
          receiptId: receiptId,
          itemName: item.name,
          itemCode: item.itemCode,
          quantity: item.quantity,
          unitPrice: item.unitPrice,
          lineTotal: item.lineTotal,
          categoryName: item.categoryName,
          sortOrder: index,
        ),
      );
    }

    final receipt = Receipt(
      id: receiptId,
      merchantName: result.merchantName,
      receiptNumber: result.receiptNumber,
      receiptDate: result.receiptDate,
      subtotal: result.subtotal,
      tax: result.tax,
      total: result.total,
      currency: result.currency,
      sourceType: result.sourceType,
      expenseType: _isBusiness || preferences.businessExpense ? 'business' : 'personal',
      isSharedWithFamily: true,
      isLongStitch: result.isLongStitch,
      uploadedByUserId: profile?.id ?? 'local-user',
      uploadedByName: profile?.fullName ?? 'You',
      familyGroupId: group?.id,
      rawOcrText: result.rawText,
      notes: '',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      isDeleted: false,
      deletedAt: null,
      syncStatus: 'pending',
    );

    final attachments = result.attachments
        .map(
          (attachment) => ReceiptAttachment(
            id: attachment.id,
            receiptId: receiptId,
            fileName: attachment.fileName,
            mimeType: attachment.mimeType,
            segmentIndex: attachment.segmentIndex,
            isStitched: attachment.isStitched,
            fileBytes: attachment.fileBytes,
            createdAt: attachment.createdAt,
          ),
        )
        .toList();

    await ref
        .read(receiptRepositoryProvider)
        .saveCompleteReceipt(
          receipt: receipt,
          items: items,
          attachments: attachments,
        );
  }

  Future<void> _processImages(
    List<XFile> files, {
    required String sourceType,
    List<Uint8List>? imageBytes,
  }) async {
    _cancelAutoCaptureTimer();
    setState(() {
      _processing = true;
    });
    try {
      var result =
          await ReceiptOcrService(
            merchantLogoService: ref.read(merchantLogoServiceProvider),
          ).processImageSegments(
            files,
            sourceType: sourceType,
            isLongStitch: files.length > 1,
            imageBytes: imageBytes,
          );

      if (_aiScan && result.attachments.isNotEmpty) {
        final firstBytes = result.attachments.first.fileBytes;
        final aiResult = await const AiReceiptService().processReceiptWithAi(
          imageBytes: firstBytes,
          rawOcrText: result.rawText,
          sourceType: sourceType,
          isBusiness: _isBusiness,
        );
        if (aiResult != null) {
          result = aiResult.copyWith(
            attachments: result.attachments,
            isLongStitch: result.isLongStitch,
          );
        }
      }

      final autoSave = _autoSave;
      final multiScan = _multiScan;

      if (autoSave) {
        await _autoSaveResult(result);
        if (mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  'Auto-saved ${result.merchantName} (\$${result.total.toStringAsFixed(2)})',
                ),
              ),
            );
          if (multiScan) {
            _resetCaptureState();
            await _ensureCameraReadyAndStream();
          } else {
            context.go('/dashboard');
          }
        }
      } else {
        if (mounted) await _showReview(result);
      }
    } catch (error) {
      _showError('Could not read receipt: $error');
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _scanAndContinue() async {
    _cancelAutoCaptureTimer();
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
    _cancelAutoCaptureTimer();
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
      final multiScan = _multiScan;
      if (multiScan) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saved! Ready for next scan.')),
        );
        _resetCaptureState();
        await _ensureCameraReadyAndStream();
      } else {
        context.go('/dashboard');
      }
    }
  }

  void _resetCaptureState() {
    if (!mounted) return;
    _cancelAutoCaptureTimer();
    setState(() {
      _processing = false;
      _capturedFiles.clear();
      _capturedSegments.clear();
      _captureMode = _CaptureMode.single;
      _autoCaptureSecondsRemaining = null;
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
    ref.listen<AsyncValue<bool>>(autoSaveReceiptProvider, (_, next) {
      final val = next.valueOrNull;
      if (val != null && val != _autoSave && mounted) {
        setState(() => _autoSave = val);
      }
    });
    ref.listen<AsyncValue<bool>>(multiReceiptScanProvider, (_, next) {
      final val = next.valueOrNull;
      if (val != null && val != _multiScan && mounted) {
        setState(() => _multiScan = val);
      }
    });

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
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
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
                        if (_autoCaptureSecondsRemaining != null)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: _AutoCaptureOverlay(
                                secondsRemaining: _autoCaptureSecondsRemaining!,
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
                        if (_capturedSegments.isEmpty && !_processing && _autoCaptureSecondsRemaining == null)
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
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const CircularProgressIndicator(),
                                  const SizedBox(height: 12),
                                  Text(
                                    _autoSave
                                        ? 'Auto-saving receipt...'
                                        : 'Reading text on your device...',
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            _QuickOptionsToolbar(
              autoCrop: _autoCrop,
              autoSave: _autoSave,
              multiScan: _multiScan,
              aiScan: _aiScan,
              isBusiness: _isBusiness,
              onAutoCropChanged: _processing || _isCapturing ? null : _setAutoCrop,
              onAutoSaveChanged: (val) => unawaited(_toggleAutoSave(val)),
              onMultiScanChanged: (val) => unawaited(_toggleMultiScan(val)),
              onAiScanChanged: (val) => setState(() => _aiScan = val),
              onBusinessChanged: _toggleBusiness,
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
                              : () => _captureSinglePicture(isAutoCapture: false),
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
                              : () => _captureMultiplePicture(isAutoCapture: false),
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

class _QuickOptionsToolbar extends StatelessWidget {
  const _QuickOptionsToolbar({
    required this.autoCrop,
    required this.autoSave,
    required this.multiScan,
    required this.aiScan,
    required this.isBusiness,
    required this.onAutoCropChanged,
    required this.onAutoSaveChanged,
    required this.onMultiScanChanged,
    required this.onAiScanChanged,
    required this.onBusinessChanged,
  });

  final bool autoCrop;
  final bool autoSave;
  final bool multiScan;
  final bool aiScan;
  final bool isBusiness;
  final ValueChanged<bool>? onAutoCropChanged;
  final ValueChanged<bool> onAutoSaveChanged;
  final ValueChanged<bool> onMultiScanChanged;
  final ValueChanged<bool> onAiScanChanged;
  final ValueChanged<bool> onBusinessChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: _ToolbarTogglePill(
                  label: 'Auto-Crop',
                  icon: Icons.crop_free_rounded,
                  enabled: autoCrop,
                  onTap: onAutoCropChanged == null
                      ? null
                      : () => onAutoCropChanged!(!autoCrop),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _ToolbarTogglePill(
                  label: 'Auto-Save',
                  icon: Icons.bolt_rounded,
                  enabled: autoSave,
                  onTap: () => onAutoSaveChanged(!autoSave),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _ToolbarTogglePill(
                  label: 'Batch Scan',
                  icon: Icons.layers_outlined,
                  enabled: multiScan,
                  onTap: () => onMultiScanChanged(!multiScan),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: _ToolbarTogglePill(
                  label: 'AI Scan',
                  icon: Icons.auto_awesome_rounded,
                  enabled: aiScan,
                  onTap: () => onAiScanChanged(!aiScan),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _ToolbarTogglePill(
                  label: isBusiness ? 'Business' : 'Personal',
                  icon: isBusiness
                      ? Icons.work_outline_rounded
                      : Icons.person_outline_rounded,
                  enabled: isBusiness,
                  onTap: () => onBusinessChanged(!isBusiness),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ToolbarTogglePill extends StatelessWidget {
  const _ToolbarTogglePill({
    required this.label,
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final backgroundColor =
        enabled ? AppColors.primaryContainer : const Color(0xFFFFFFFF);
    final borderColor =
        enabled ? const Color(0xFFFDE68A) : AppColors.border;
    final textColor =
        enabled ? const Color(0xFF92400E) : AppColors.mutedText;

    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: textColor),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                enabled ? Icons.toggle_on_rounded : Icons.toggle_off_rounded,
                size: 16,
                color: textColor,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AutoCaptureOverlay extends StatelessWidget {
  const _AutoCaptureOverlay({required this.secondsRemaining});

  final int secondsRemaining;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.72),
              border: Border.all(color: AppColors.primary, width: 3),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: animation,
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: Text(
                '$secondsRemaining',
                key: ValueKey<int>(secondsRemaining),
                style: const TextStyle(
                  color: AppColors.onPrimary,
                  fontSize: 44,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.primaryContainer),
            ),
            child: const Text(
              'Hold steady...',
              style: TextStyle(
                color: AppColors.onPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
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
