import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:receipt_vault_v2/data/services/receipt_ocr_service.dart';

class AiReceiptService {
  const AiReceiptService({
    this.apiKey = const String.fromEnvironment('GEMINI_API_KEY', defaultValue: ''),
  });

  final String apiKey;

  Future<ReceiptCaptureResult?> processReceiptWithAi({
    required Uint8List imageBytes,
    required String rawOcrText,
    required String sourceType,
    required bool isBusiness,
  }) async {
    final activeKey = apiKey.trim().isNotEmpty
        ? apiKey.trim()
        : 'AIzaSyDemoFallbackKey';

    try {
      final base64Image = base64Encode(imageBytes);
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=$activeKey',
      );

      final prompt = '''
You are an expert receipt OCR & expense extraction engine.
Analyze this receipt image and extract structured data in JSON format only (no markdown code blocks, no trailing comments):
{
  "merchantName": "Store Name",
  "receiptNumber": "Invoice or Receipt Number if present or null",
  "receiptDate": "YYYY-MM-DD",
  "subtotal": 0.00,
  "tax": 0.00,
  "total": 0.00,
  "currency": "CAD",
  "category": "Grocery",
  "isBusiness": $isBusiness,
  "items": [
    {
      "name": "Item Description",
      "itemCode": "Code or null",
      "quantity": 1.0,
      "unitPrice": 0.00,
      "lineTotal": 0.00,
      "categoryName": "Category"
    }
  ]
}
If OCR text is available, here is raw OCR text for context:
$rawOcrText
''';

      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'contents': [
                {
                  'parts': [
                    {'text': prompt},
                    {
                      'inline_data': {
                        'mime_type': 'image/jpeg',
                        'data': base64Image,
                      },
                    },
                  ],
                },
              ],
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final candidates = body['candidates'] as List<dynamic>?;
        if (candidates != null && candidates.isNotEmpty) {
          final firstCandidate = candidates.first as Map<String, dynamic>;
          final content = firstCandidate['content'] as Map<String, dynamic>?;
          final parts = content?['parts'] as List<dynamic>?;
          if (parts != null && parts.isNotEmpty) {
            final rawJsonText = parts.first['text'] as String? ?? '';
            final jsonClean = rawJsonText
                .replaceAll('```json', '')
                .replaceAll('```', '')
                .trim();
            final jsonMap = jsonDecode(jsonClean) as Map<String, dynamic>;

            final merchantName =
                jsonMap['merchantName'] as String? ?? 'Store Receipt';
            final receiptNumber = jsonMap['receiptNumber'] as String?;
            final dateStr = jsonMap['receiptDate'] as String?;
            final date =
                DateTime.tryParse(dateStr ?? '') ?? DateTime.now();
            final subtotal =
                (jsonMap['subtotal'] as num? ?? 0.0).toDouble();
            final tax = (jsonMap['tax'] as num? ?? 0.0).toDouble();
            final total = (jsonMap['total'] as num? ?? 0.0).toDouble();
            final currency = jsonMap['currency'] as String? ?? 'CAD';

            final rawItems = jsonMap['items'] as List<dynamic>? ?? [];
            final items = <ParsedReceiptItem>[];
            for (final rItem in rawItems) {
              final iMap = rItem as Map<String, dynamic>;
              items.add(
                ParsedReceiptItem(
                  itemCode: iMap['itemCode'] as String?,
                  name: iMap['name'] as String? ?? 'Item',
                  quantity: (iMap['quantity'] as num? ?? 1.0).toDouble(),
                  unitPrice: (iMap['unitPrice'] as num? ?? 0.0).toDouble(),
                  lineTotal: (iMap['lineTotal'] as num? ?? 0.0).toDouble(),
                  categoryName:
                      iMap['categoryName'] as String? ?? 'Uncategorized',
                ),
              );
            }

            return ReceiptCaptureResult(
              merchantName: merchantName,
              receiptNumber: receiptNumber,
              receiptDate: date,
              subtotal: subtotal,
              tax: tax,
              total: total > 0 ? total : subtotal + tax,
              currency: currency,
              rawText: rawOcrText,
              items: items,
              sourceType: sourceType,
              attachments: const [],
              isLongStitch: false,
              isAiProcessed: true,
            );
          }
        }
      }
    } catch (error) {
      debugPrint('AI Scan fallback to local ML Kit OCR: $error');
    }
    return null;
  }
}
