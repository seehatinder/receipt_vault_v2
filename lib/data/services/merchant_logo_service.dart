import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

class MerchantLogoResult {
  const MerchantLogoResult({
    required this.merchantName,
    required this.confidence,
    required this.matchSource,
    required this.logoCropBytes,
    required this.defaultCategory,
  });

  final String merchantName;
  final double confidence;
  final String matchSource;
  final Uint8List? logoCropBytes;
  final String? defaultCategory;

  MerchantLogoResult copyWith({
    String? merchantName,
    double? confidence,
    String? matchSource,
    Uint8List? logoCropBytes,
    String? defaultCategory,
  }) {
    return MerchantLogoResult(
      merchantName: merchantName ?? this.merchantName,
      confidence: confidence ?? this.confidence,
      matchSource: matchSource ?? this.matchSource,
      logoCropBytes: logoCropBytes ?? this.logoCropBytes,
      defaultCategory: defaultCategory ?? this.defaultCategory,
    );
  }
}

class MerchantLogoService {
  const MerchantLogoService({
    this.visionEndpoint = const String.fromEnvironment(
      'MERCHANT_LOGO_ENDPOINT',
    ),
  });

  final String visionEndpoint;

  Future<MerchantLogoResult?> identifyMerchant({
    required Uint8List receiptBytes,
    String? rawOcrText,
  }) async {
    final crop = _cropHeader(receiptBytes);
    if (visionEndpoint.isNotEmpty && crop != null) {
      final result = await _identifyWithVision(crop, rawOcrText);
      if (result != null) return result;
    }

    return _matchHeaderText(rawOcrText ?? '', crop);
  }

  Uint8List? _cropHeader(Uint8List bytes) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null || decoded.width == 0 || decoded.height == 0) {
        return null;
      }
      final height = (decoded.height * 0.25).round().clamp(1, decoded.height);
      final cropped = img.copyCrop(
        decoded,
        x: 0,
        y: 0,
        width: decoded.width,
        height: height,
      );
      return Uint8List.fromList(img.encodeJpg(cropped, quality: 72));
    } on Exception {
      return null;
    }
  }

  Future<MerchantLogoResult?> _identifyWithVision(
    Uint8List crop,
    String? rawOcrText,
  ) async {
    try {
      final response = await http
          .post(
            Uri.parse(visionEndpoint),
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({
              'imageBase64': base64Encode(crop),
              'rawOcrHeader': _headerText(rawOcrText ?? ''),
              'prompt': 'Identify the retailer logo in this receipt header. Return JSON with merchantName, confidence from 0 to 1, and optional defaultCategory.',
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      final name = decoded['merchantName'];
      final confidence = decoded['confidence'];
      if (name is! String || name.trim().isEmpty || confidence is! num) {
        return null;
      }
      return MerchantLogoResult(
        merchantName: name.trim(),
        confidence: confidence.toDouble().clamp(0, 1),
        matchSource: 'logo_ai',
        logoCropBytes: crop,
        defaultCategory: decoded['defaultCategory'] is String
            ? decoded['defaultCategory'] as String
            : null,
      );
    } on Exception {
      return null;
    }
  }

  MerchantLogoResult? _matchHeaderText(String text, Uint8List? crop) {
    final header = _headerText(text);
    if (header.isEmpty) return null;
    final normalized = header
        .toUpperCase()
        .replaceAll('0', 'O')
        .replaceAll(RegExp(r'[^A-Z]'), ' ');
    final compact = normalized.replaceAll(' ', '');

    const aliases = <_MerchantAlias>[
      _MerchantAlias(
        name: 'Costco Wholesale',
        category: 'Grocery',
        confidence: 0.96,
        patterns: ['COSTCO', 'C0STC0'],
      ),
      _MerchantAlias(
        name: 'Walmart',
        category: 'Grocery',
        confidence: 0.94,
        patterns: ['WALMART', 'WAL MART', 'WAL-MART'],
      ),
      _MerchantAlias(
        name: 'Canadian Tire',
        category: 'Electronics',
        confidence: 0.96,
        patterns: ['CANADIAN TIRE', 'CANADIANTIRE'],
      ),
      _MerchantAlias(
        name: 'No Frills',
        category: 'Grocery',
        confidence: 0.94,
        patterns: ['NO FRILLS', 'NOFRILLS'],
      ),
      _MerchantAlias(
        name: 'Shoppers Drug Mart',
        category: 'Health',
        confidence: 0.94,
        patterns: ['SHOPPERS DRUG', 'SHOPPERSDRUG'],
      ),
      _MerchantAlias(
        name: 'Shell',
        category: 'Fuel',
        confidence: 0.91,
        patterns: ['SHELL'],
      ),
      _MerchantAlias(
        name: 'Esso',
        category: 'Fuel',
        confidence: 0.91,
        patterns: ['ESSO'],
      ),
      _MerchantAlias(
        name: 'Tim Hortons',
        category: 'Restaurant',
        confidence: 0.94,
        patterns: ['TIM HORTONS', 'TIMHORTONS'],
      ),
      _MerchantAlias(
        name: 'The Home Depot',
        category: 'Electronics',
        confidence: 0.94,
        patterns: ['HOME DEPOT', 'HOMEDEPOT'],
      ),
      _MerchantAlias(
        name: 'Loblaws',
        category: 'Grocery',
        confidence: 0.91,
        patterns: ['LOBLAWS'],
      ),
      _MerchantAlias(
        name: 'Metro',
        category: 'Grocery',
        confidence: 0.88,
        patterns: ['METRO'],
      ),
    ];

    for (final alias in aliases) {
      if (alias.patterns.any((pattern) {
        final patternCompact = pattern.toUpperCase().replaceAll(
          RegExp(r'[^A-Z]'),
          '',
        );
        return normalized.contains(pattern.toUpperCase()) ||
            compact.contains(patternCompact);
      })) {
        return MerchantLogoResult(
          merchantName: alias.name,
          confidence: alias.confidence,
          matchSource: 'header_ocr',
          logoCropBytes: crop,
          defaultCategory: alias.category,
        );
      }
    }
    return null;
  }

  String _headerText(String text) => text
      .split(RegExp(r'[\r\n]+'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .take(6)
      .join(' ');
}

class _MerchantAlias {
  const _MerchantAlias({
    required this.name,
    required this.category,
    required this.confidence,
    required this.patterns,
  });

  final String name;
  final String category;
  final double confidence;
  final List<String> patterns;
}
