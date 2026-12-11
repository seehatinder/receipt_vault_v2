import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/services/image_stitch_service.dart';
import 'package:receipt_vault_v2/data/services/merchant_logo_service.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:uuid/uuid.dart';

List<Object> _prepareMlKitBytes(List<Object> args) {
  final bytes = args[0] as Uint8List;
  final isAndroid = args[1] as bool;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Could not decode the cropped receipt.');
  }
  var image = img.bakeOrientation(decoded);
  if (isAndroid && (image.width.isOdd || image.height.isOdd)) {
    image = img.copyResize(
      image,
      width: image.width.isOdd ? image.width - 1 : image.width,
      height: image.height.isOdd ? image.height - 1 : image.height,
      interpolation: img.Interpolation.average,
    );
  }
  final width = image.width;
  final height = image.height;
  if (isAndroid) {
    final nv21 = Uint8List(width * height + (width * height ~/ 2));
    var offset = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final pixel = image.getPixel(x, y);
        final luminance = (0.299 * pixel.r + 0.587 * pixel.g + 0.114 * pixel.b)
            .round();
        nv21[offset++] = luminance.clamp(0, 255);
      }
    }
    for (var y = 0; y < height; y += 2) {
      for (var x = 0; x < width; x += 2) {
        final pixel = image.getPixel(x, y);
        final red = pixel.r.toDouble();
        final green = pixel.g.toDouble();
        final blue = pixel.b.toDouble();
        final v = (128 + 0.5 * red - 0.419 * green - 0.081 * blue).round();
        final u = (128 - 0.169 * red - 0.331 * green + 0.5 * blue).round();
        nv21[offset++] = v.clamp(0, 255);
        nv21[offset++] = u.clamp(0, 255);
      }
    }
    return [nv21, width, height];
  }

  final bgra = Uint8List(width * height * 4);
  var offset = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final pixel = image.getPixel(x, y);
      bgra[offset++] = pixel.b.toInt();
      bgra[offset++] = pixel.g.toInt();
      bgra[offset++] = pixel.r.toInt();
      bgra[offset++] = 255;
    }
  }
  return [bgra, width, height];
}

class ParsedReceiptItem {
  const ParsedReceiptItem({
    required this.itemCode,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    required this.categoryName,
  });

  final String? itemCode;
  final String name;
  final double quantity;
  final double unitPrice;
  final double lineTotal;
  final String categoryName;
}

class ReceiptCaptureResult {
  const ReceiptCaptureResult({
    required this.merchantName,
    required this.receiptNumber,
    required this.receiptDate,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.currency,
    required this.rawText,
    required this.items,
    required this.sourceType,
    required this.attachments,
    required this.isLongStitch,
    this.merchantLogoResult,
    this.isAiProcessed = false,
  });

  final String merchantName;
  final String? receiptNumber;
  final DateTime receiptDate;
  final double subtotal;
  final double tax;
  final double total;
  final String currency;
  final String rawText;
  final List<ParsedReceiptItem> items;
  final String sourceType;
  final List<ReceiptAttachment> attachments;
  final bool isLongStitch;
  final MerchantLogoResult? merchantLogoResult;
  final bool isAiProcessed;

  ReceiptCaptureResult copyWith({
    List<ReceiptAttachment>? attachments,
    bool? isLongStitch,
    bool? isAiProcessed,
  }) {
    return ReceiptCaptureResult(
      merchantName: merchantName,
      receiptNumber: receiptNumber,
      receiptDate: receiptDate,
      subtotal: subtotal,
      tax: tax,
      total: total,
      currency: currency,
      rawText: rawText,
      items: items,
      sourceType: sourceType,
      attachments: attachments ?? this.attachments,
      isLongStitch: isLongStitch ?? this.isLongStitch,
      merchantLogoResult: merchantLogoResult,
      isAiProcessed: isAiProcessed ?? this.isAiProcessed,
    );
  }
}

class ReceiptOcrService {
  const ReceiptOcrService({
    this.merchantLogoService = const MerchantLogoService(),
  });

  final MerchantLogoService merchantLogoService;

  Future<ReceiptCaptureResult> processImageSegments(
    List<XFile> segments, {
    required String sourceType,
    bool isLongStitch = false,
    List<Uint8List>? imageBytes,
  }) async {
    if (segments.isEmpty) {
      throw ArgumentError('At least one image is required.');
    }
    if (imageBytes != null && imageBytes.length != segments.length) {
      throw ArgumentError.value(
        imageBytes.length,
        'imageBytes.length',
        'The number of image byte arrays must match the image segments.',
      );
    }

    final texts = <String>[];
    final attachments = <ReceiptAttachment>[];
    final segmentBytes = <Uint8List>[];
    Uint8List? firstSegmentBytes;
    TextRecognizer? recognizer;
    try {
      if (!kIsWeb) {
        recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      }

      for (var index = 0; index < segments.length; index++) {
        final file = segments[index];
        final bytes = imageBytes == null
            ? await file.readAsBytes()
            : imageBytes[index];
        segmentBytes.add(bytes);
        firstSegmentBytes ??= bytes;
        final mimeType = _imageMimeType(file.name);
        final String text;
        if (kIsWeb) {
          text = _webFallbackReceipt;
        } else {
          final inputImage = imageBytes == null
              ? InputImage.fromFilePath(file.path)
              : await _inputImageFromBytes(bytes);
          text = (await recognizer!.processImage(inputImage)).text;
        }
        texts.add(text);
        attachments.add(
          ReceiptAttachment(
            id: const Uuid().v4(),
            receiptId: '',
            fileName: file.name.isEmpty
                ? 'receipt-${index + 1}.jpg'
                : file.name,
            mimeType: mimeType,
            segmentIndex: index,
            isStitched: false,
            fileBytes: bytes,
            createdAt: DateTime.now(),
          ),
        );
      }
    } finally {
      await recognizer?.close();
    }

    if (segmentBytes.length > 1) {
      final stitchedBytes = await stitchReceiptImages(segmentBytes);
      attachments.insert(
        0,
        ReceiptAttachment(
          id: const Uuid().v4(),
          receiptId: '',
          fileName: 'stitched_receipt.jpg',
          mimeType: 'image/jpeg',
          segmentIndex: 0,
          isStitched: true,
          fileBytes: stitchedBytes,
          createdAt: DateTime.now(),
        ),
      );
    }

    final rawText = _mergeSegmentText(texts);
    final merchantLogoResult = firstSegmentBytes == null
        ? null
        : await merchantLogoService.identifyMerchant(
            receiptBytes: firstSegmentBytes,
            rawOcrText: rawText,
          );
    final trustedMerchant =
        merchantLogoResult != null && merchantLogoResult.confidence >= 0.70
        ? merchantLogoResult.merchantName
        : null;
    final parsed = parseRawText(
      rawText,
      sourceType: sourceType,
      merchantNameOverride: trustedMerchant,
      merchantLogoResult: merchantLogoResult,
    );
    return parsed.copyWith(
      attachments: attachments,
      isLongStitch: isLongStitch,
    );
  }

  Future<InputImage> _inputImageFromBytes(Uint8List bytes) async {
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    final prepared = await compute(_prepareMlKitBytes, <Object>[
      bytes,
      isAndroid,
    ]);
    final inputBytes = prepared[0] as Uint8List;
    final width = prepared[1] as int;
    final height = prepared[2] as int;
    if (isAndroid) {
      return InputImage.fromBytes(
        bytes: inputBytes,
        metadata: InputImageMetadata(
          size: Size(width.toDouble(), height.toDouble()),
          rotation: InputImageRotation.rotation0deg,
          format: InputImageFormat.nv21,
          bytesPerRow: width,
        ),
      );
    }
    return InputImage.fromBytes(
      bytes: inputBytes,
      metadata: InputImageMetadata(
        size: Size(width.toDouble(), height.toDouble()),
        rotation: InputImageRotation.rotation0deg,
        format: InputImageFormat.bgra8888,
        bytesPerRow: width * 4,
      ),
    );
  }

  Future<ReceiptCaptureResult> processPdfBytes({
    required Uint8List bytes,
    required String fileName,
    String sourceType = 'pdf',
  }) async {
    final document = PdfDocument(inputBytes: bytes);
    try {
      final text = PdfTextExtractor(document).extractText();
      final parsed = parseRawText(text, sourceType: sourceType);
      return parsed.copyWith(
        attachments: [
          ReceiptAttachment(
            id: const Uuid().v4(),
            receiptId: '',
            fileName: fileName,
            mimeType: 'application/pdf',
            segmentIndex: 0,
            isStitched: false,
            fileBytes: bytes,
            createdAt: DateTime.now(),
          ),
        ],
      );
    } finally {
      document.dispose();
    }
  }

  ReceiptCaptureResult parseRawText(
    String rawText, {
    String sourceType = 'email_invoice',
    String? merchantNameOverride,
    MerchantLogoResult? merchantLogoResult,
  }) {
    final lines = rawText
        .split(RegExp(r'[\r\n]+'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    final merchant = merchantNameOverride ?? _extractMerchant(lines);
    final receiptNumber = _extractReceiptNumber(rawText);
    final receiptDate = _extractDate(rawText) ?? DateTime.now();
    final items = _extractItems(lines, merchantName: merchant);
    final itemSubtotal = items.fold<double>(
      0,
      (sum, item) => sum + item.lineTotal,
    );
    final totals = _extractTotals(lines, itemSubtotal);

    return ReceiptCaptureResult(
      merchantName: merchant,
      receiptNumber: receiptNumber,
      receiptDate: receiptDate,
      subtotal: totals.subtotal,
      tax: totals.tax,
      total: totals.total,
      currency:
          RegExp(r'\b(?:USD|US\$)\b', caseSensitive: false).hasMatch(rawText)
          ? 'USD'
          : 'CAD',
      rawText: rawText,
      items: items,
      sourceType: sourceType,
      attachments: const [],
      isLongStitch: false,
      merchantLogoResult: merchantLogoResult,
    );
  }

  static const _webFallbackReceipt = '''
WALMART SUPERCENTER
123 Main Street, Toronto ON
Date: 2026-04-15
Receipt # 004281
401234567890 BANANAS 2.49
006820001002 MILK 4.29
GROCERY SUBTOTAL 6.78
HST 0.88
TOTAL 7.66
''';

  String _mergeSegmentText(List<String> segments) {
    final merged = <String>[];
    for (final segment in segments) {
      final lines = segment
          .split(RegExp(r'[\r\n]+'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      var overlap = 0;
      final maxOverlap = lines.length < merged.length
          ? lines.length
          : merged.length;
      for (var length = maxOverlap; length > 0; length--) {
        final previous = merged.sublist(merged.length - length);
        if (listEquals(previous, lines.sublist(0, length))) {
          overlap = length;
          break;
        }
      }
      merged.addAll(lines.skip(overlap));
    }
    return merged.join('\n');
  }

  String _extractMerchant(List<String> lines) {
    final vendorLine = lines.firstWhere(
      (line) => RegExp(
        r'^(?:vendor|merchant|from)\s*:',
        caseSensitive: false,
      ).hasMatch(line),
      orElse: () => '',
    );
    if (vendorLine.isNotEmpty) {
      return vendorLine.replaceFirst(RegExp(r'^[^:]+:\s*'), '').trim();
    }

    for (final knownMerchant in [
      'Walmart',
      'Costco',
      'Canadian Tire',
      'No Frills',
    ]) {
      final line = lines.where(
        (value) => value.toLowerCase().contains(knownMerchant.toLowerCase()),
      );
      if (line.isNotEmpty) return line.first;
    }
    return lines.firstWhere(
      (line) =>
          !RegExp(
            r'^(?:invoice|order|receipt|date|tel|phone|www\.|https?:)',
            caseSensitive: false,
          ).hasMatch(line) &&
          !RegExp(r'\d{2,}').hasMatch(line),
      orElse: () => lines.isEmpty ? 'Unknown Merchant' : lines.first,
    );
  }

  String? _extractReceiptNumber(String text) {
    final match = RegExp(
      r'(?:invoice|order|receipt)\s*(?:number|no\.?|#)?\s*[:#-]?\s*([A-Z0-9-]{3,})',
      caseSensitive: false,
    ).firstMatch(text);
    return match?.group(1);
  }

  DateTime? _extractDate(String text) {
    final iso = RegExp(r'\b(20\d{2})[-/](\d{1,2})[-/](\d{1,2})\b')
        .firstMatch(text);
    if (iso != null) {
      return DateTime.tryParse(
        '${iso.group(1)}-${iso.group(2)!.padLeft(2, '0')}-${iso.group(3)!.padLeft(2, '0')}',
      );
    }
    final local = RegExp(r'\b(\d{1,2})/(\d{1,2})/(20\d{2})\b').firstMatch(text);
    if (local != null) {
      return DateTime(
        int.parse(local.group(3)!),
        int.parse(local.group(1)!),
        int.parse(local.group(2)!),
      );
    }
    return null;
  }

  _ReceiptTotals _extractTotals(List<String> lines, double itemSubtotal) {
    final extractedSubtotal =
        _largestPositive(
          _findLabeledAmounts(
            lines,
            RegExp(
              r'\b(?:sub[\s-]*total|merchandise\s+total)\b',
              caseSensitive: false,
            ),
          ),
        ) ??
        0;
    final extractedTax =
        _largestPositive(
          _findLabeledAmounts(
            lines,
            RegExp(r'\b(?:gst|hst|pst|qst|tax)\b', caseSensitive: false),
          ),
        ) ??
        0;
    final paidAmounts = <double>[];
    final paidPattern = RegExp(
      r'\b(?:amount\s+paid|total\s+paid|paid|payment|visa|mastercard|amex|debit|interac|credit\s+card|tender|charge|approved|eft)\b',
      caseSensitive: false,
    );
    final excludedPayment = RegExp(
      r'\b(?:change\s+due|cash\s*back|cashback)\b',
      caseSensitive: false,
    );
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (!excludedPayment.hasMatch(line) && paidPattern.hasMatch(line)) {
        paidAmounts.addAll(_amountsOnOrFollowing(lines, index));
      }
    }

    final totalAmounts = <double>[];
    final totalPattern = RegExp(
      r'\b(?:grand\s+total|total\s+(?:cad|usd)|balance\s+due|amount\s+due|invoice\s+total|total)\b',
      caseSensitive: false,
    );
    final excludedTotal = RegExp(
      r'\b(?:sub[\s-]*total|total\s+items|total\s+savings)\b',
      caseSensitive: false,
    );
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (!excludedTotal.hasMatch(line) && totalPattern.hasMatch(line)) {
        totalAmounts.addAll(_amountsOnOrFollowing(lines, index));
      }
    }

    final subtotal = extractedSubtotal > 0 ? extractedSubtotal : itemSubtotal;
    final tax = extractedTax;
    final paidTotal = _largestPositive(paidAmounts);
    final labeledTotal = _largestPositive(totalAmounts);
    final parsedTotal = paidTotal ?? labeledTotal;
    final fallbackTotal = subtotal > 0 ? subtotal + tax : itemSubtotal + tax;
    return _ReceiptTotals(
      subtotal: subtotal,
      tax: tax,
      total: parsedTotal == null || parsedTotal == 0
          ? fallbackTotal
          : parsedTotal,
    );
  }

  List<double> _findLabeledAmounts(List<String> lines, RegExp label) {
    final amounts = <double>[];
    for (var index = 0; index < lines.length; index++) {
      if (label.hasMatch(lines[index])) {
        amounts.addAll(_amountsOnOrFollowing(lines, index));
      }
    }
    return amounts.isEmpty ? const [] : amounts;
  }

  List<double> _amountsOnOrFollowing(List<String> lines, int index) {
    final found = _extractAmounts(lines[index]);
    if (found.isNotEmpty) return found;
    final following = <double>[];
    for (
      var offset = 1;
      offset <= 2 && index + offset < lines.length;
      offset++
    ) {
      final line = lines[index + offset].trim();
      if (!_isStandaloneAmount(line)) break;
      following.addAll(_extractAmounts(line));
    }
    return following;
  }

  List<double> _extractAmounts(String line) {
    final pattern = RegExp(
      r'(?:(?:CAD|USD|CA\$|US\$)\s*)?[\(\[]?\s*-?\s*\$?\s*\d[\d,]*\.\d{2}\s*(?:CR|DR)?[\)\]]?',
      caseSensitive: false,
    );
    return pattern
        .allMatches(line)
        .map((match) => _parseAmount(match.group(0)!))
        .whereType<double>()
        .toList();
  }

  bool _isStandaloneAmount(String line) => RegExp(
    r'^(?:(?:CAD|USD|CA\$|US\$)\s*)?[\(\[]?\s*-?\s*\$?\s*\d[\d,]*\.\d{2}\s*(?:CR|DR)?[\)\]]?$',
    caseSensitive: false,
  ).hasMatch(line);

  double? _largestPositive(List<double> amounts) {
    final valid = amounts.where((amount) => amount > 0).toList();
    if (valid.isEmpty) return null;
    return valid.reduce((left, right) => left > right ? left : right);
  }

  List<ParsedReceiptItem> _extractItems(
    List<String> lines, {
    required String merchantName,
  }) {
    final items = <ParsedReceiptItem>[];
    final pricePattern = RegExp(
      r'(-?\$?\s*\d[\d,]*\.\d{2})(?:\s+[A-Z])?\s*$',
      caseSensitive: false,
    );
    final skipped = RegExp(
      r'\b(sub\s*total|subtotal|gst|hst|pst|qst|tax|grand\s*total|total|amount\s*due|balance\s*due|change|cash|visa|mastercard|debit|invoice|order|receipt|date)\b',
      caseSensitive: false,
    );
    final pendingLines = <String>[];

    for (var line in lines) {
      if (line.toLowerCase() == merchantName.toLowerCase() ||
          skipped.hasMatch(line)) {
        pendingLines.clear();
        continue;
      }

      final match = pricePattern.firstMatch(line);
      if (match == null) {
        if (_isLeadingCodeLine(line)) {
          if (items.isNotEmpty && pendingLines.isNotEmpty) {
            _appendContinuation(items, pendingLines.join(' '));
          }
          pendingLines
            ..clear()
            ..add(line);
        } else if (items.isNotEmpty && _isLikelyItemContinuation(line)) {
          pendingLines.add(line);
        }
        continue;
      }

      final amount = _parseAmount(match.group(1)!);
      if (amount == null || amount <= 0) continue;

      final currentPrefix = line.substring(0, match.start).trim();
      final current = _parseItemLine(currentPrefix);
      var itemPrefix = currentPrefix;

      if (pendingLines.isNotEmpty) {
        final pending = pendingLines.join(' ');
        if (items.isNotEmpty &&
            current.itemCode != null &&
            current.name.isNotEmpty) {
          _appendContinuation(items, pending);
        } else {
          itemPrefix = '$pending $currentPrefix'.trim();
        }
        pendingLines.clear();
      }

      final parsedLine = _parseItemLine(itemPrefix);
      final name = _formatItemName(parsedLine.name);
      if (name.length < 2 ||
          RegExp(r'^[\d\s-]+$').hasMatch(name) ||
          parsedLine.itemCode == null && current.itemCode != null) {
        continue;
      }

      final quantity = parsedLine.quantity;
      final unitPrice = parsedLine.priceIsPerUnit ? amount : amount / quantity;
      final lineTotal = parsedLine.priceIsPerUnit ? amount * quantity : amount;
      items.add(
        ParsedReceiptItem(
          itemCode: parsedLine.itemCode,
          name: name,
          quantity: quantity,
          unitPrice: unitPrice,
          lineTotal: lineTotal,
          categoryName: _categoryFor(name),
        ),
      );
    }

    if (pendingLines.isNotEmpty && items.isNotEmpty) {
      _appendContinuation(items, pendingLines.join(' '));
    }

    return items;
  }

  bool _isLikelyItemContinuation(String line) {
    final value = line.trim();
    if (value.isEmpty || value.length > 50) return false;
    if (RegExp(
      r'^(?:thank\s+you|visit|www\.|https?://|tel:|phone:|cashier|subtotal|total|tax|gst|hst|pst|qst)\b',
      caseSensitive: false,
    ).hasMatch(value)) {
      return false;
    }
    return RegExp(r'[A-Za-z]').hasMatch(value);
  }

  bool _isLeadingCodeLine(String line) {
    final value = line.trim();
    return RegExp(
      r'^(?:(?:SKU\s*:\s*|item\s*#\s*)[A-Z0-9][A-Z0-9-]{2,13}\b|(?=[A-Z0-9-]{4,14}(?:\s|$))(?=[A-Z0-9-]*(?:\d|-))[A-Z0-9][A-Z0-9-]{3,13}(?:\s|$))',
      caseSensitive: false,
    ).hasMatch(value);
  }

  void _appendContinuation(List<ParsedReceiptItem> items, String continuation) {
    final extra = continuation.trim();
    if (items.isEmpty || extra.isEmpty) return;
    final previous = items.removeLast();
    final name = _formatItemName('${previous.name} $extra');
    items.add(
      ParsedReceiptItem(
        itemCode: previous.itemCode,
        name: name,
        quantity: previous.quantity,
        unitPrice: previous.unitPrice,
        lineTotal: previous.lineTotal,
        categoryName: _categoryFor(name),
      ),
    );
  }

  _ParsedItemLine _parseItemLine(String prefix) {
    var itemText = prefix.trim();
    String? itemCode;

    final explicitCode = RegExp(
      r'\b(?:SKU\s*:\s*|item\s*#\s*)([A-Z0-9][A-Z0-9-]{2,13})\b',
      caseSensitive: false,
    ).firstMatch(itemText);
    if (explicitCode != null) {
      itemCode = explicitCode.group(1);
      itemText = itemText.replaceRange(
        explicitCode.start,
        explicitCode.end,
        ' ',
      );
    } else {
      final trailingUpc = RegExp(r'(?<!\S)(\d{10,13})\s*$')
          .firstMatch(itemText);
      final leadingCode = RegExp(
        r'^((?=[A-Z0-9-]{4,14}(?:\s|$))(?=[A-Z0-9-]*(?:\d|-))[A-Z0-9][A-Z0-9-]{3,13})(?:\s+(.+))?$',
        caseSensitive: false,
      ).firstMatch(itemText);
      if (trailingUpc != null) {
        itemCode = trailingUpc.group(1);
        itemText = itemText.substring(0, trailingUpc.start).trim();
      } else if (leadingCode != null) {
        itemCode = leadingCode.group(1);
        itemText = leadingCode.group(2)?.trim() ?? '';
      }
    }

    itemText = itemText
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .replaceAll(RegExp(r'^[#:\s-]+|[#:\s-]+$'), '')
        .trim();

    var quantity = 1.0;
    var priceIsPerUnit = false;
    final leadingQuantity = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(@|x)\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(itemText);
    if (leadingQuantity != null) {
      quantity = double.tryParse(leadingQuantity.group(1)!) ?? 1;
      priceIsPerUnit = leadingQuantity.group(2)!.toLowerCase() == '@';
      itemText = leadingQuantity.group(3)!.trim();
    } else {
      final trailingQuantity = RegExp(
        r'^(.+?)\s+(\d+(?:\.\d+)?)\s*@\s*$',
        caseSensitive: false,
      ).firstMatch(itemText);
      if (trailingQuantity != null) {
        itemText = trailingQuantity.group(1)!.trim();
        quantity = double.tryParse(trailingQuantity.group(2)!) ?? 1;
        priceIsPerUnit = true;
      }
    }

    return _ParsedItemLine(
      itemCode: itemCode,
      name: itemText,
      quantity: quantity > 0 ? quantity : 1,
      priceIsPerUnit: priceIsPerUnit,
    );
  }

  String _formatItemName(String value) {
    final words = value.trim().split(RegExp(r'\s+'));
    return words
        .map((word) {
          if (word.isEmpty || RegExp(r'\d').hasMatch(word)) return word;
          return word
              .split('-')
              .map((part) {
                if (part.length <= 2 && part == part.toUpperCase()) return part;
                if (part.isEmpty) return part;
                return '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}';
              })
              .join('-');
        })
        .join(' ');
  }

  String _categoryFor(String itemName) {
    final value = itemName.toLowerCase();
    if (RegExp(r'grocery|produce|milk|bread|banana|food|meat')
        .hasMatch(value)) {
      return 'Grocery';
    }
    if (RegExp(r'gas|fuel|petrol').hasMatch(value)) return 'Fuel';
    if (RegExp(r'electronic|phone|computer|cable|charger').hasMatch(value)) {
      return 'Electronics';
    }
    if (RegExp(r'pharmacy|health|vitamin|medicine').hasMatch(value)) {
      return 'Health';
    }
    if (RegExp(r'restaurant|cafe|coffee|meal').hasMatch(value)) {
      return 'Restaurant';
    }
    if (RegExp(r'hotel|flight|travel|taxi').hasMatch(value)) return 'Travel';
    if (RegExp(r'electric|water|internet|utility').hasMatch(value)) {
      return 'Utilities';
    }
    return 'Uncategorized';
  }

  double? _parseAmount(String value) {
    final trimmed = value.trim();
    final isNegative =
        trimmed.startsWith('(') ||
        trimmed.startsWith('[') ||
        RegExp(r'(^|\s)-\s*\$?\s*\d').hasMatch(trimmed) ||
        RegExp(r'\bCR\s*[\])]?$', caseSensitive: false).hasMatch(trimmed);
    final cleaned = value
        .replaceAll(RegExp(r'[^\d,.-]'), '')
        .replaceAll(',', '');
    final parsed = double.tryParse(cleaned);
    if (parsed == null) return null;
    return isNegative ? -parsed.abs() : parsed;
  }

  String _imageMimeType(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    return 'image/jpeg';
  }
}

class _ParsedItemLine {
  const _ParsedItemLine({
    required this.itemCode,
    required this.name,
    required this.quantity,
    required this.priceIsPerUnit,
  });

  final String? itemCode;
  final String name;
  final double quantity;
  final bool priceIsPerUnit;
}

class _ReceiptTotals {
  const _ReceiptTotals({
    required this.subtotal,
    required this.tax,
    required this.total,
  });

  final double subtotal;
  final double tax;
  final double total;
}
