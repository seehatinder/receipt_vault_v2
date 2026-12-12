import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

class CatalogLookupResult {
  const CatalogLookupResult({
    required this.cleanName,
    required this.category,
    this.brand,
    required this.source,
  });

  final String cleanName;
  final String? category;
  final String? brand;
  final String source;
}

class ProductLookupService {
  const ProductLookupService();

  Future<CatalogLookupResult?> lookupBarcode(String rawBarcode) async {
    final barcode = _normalizeBarcode(rawBarcode);
    if (barcode.isEmpty) return null;

    // 1. Try Supabase Merchant Catalog First
    final supabaseResult = await _lookupSupabase(barcode: barcode);
    if (supabaseResult != null) return supabaseResult;

    // 2. Fallback to Open Food Facts
    return _lookupOpenFoodFacts(barcode);
  }

  Future<CatalogLookupResult?> lookupByRawItemKey(
      String merchantName, String rawItemKey) async {
    if (merchantName.trim().isEmpty || rawItemKey.trim().isEmpty) return null;
    return _lookupSupabase(merchantName: merchantName, rawItemKey: rawItemKey);
  }

  String _normalizeBarcode(String raw) {
    // Keep only digits
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 6) return '';
    return digits;
  }

  Future<CatalogLookupResult?> _lookupSupabase({
    String? barcode,
    String? merchantName,
    String? rawItemKey,
  }) async {
    try {
      final supabase = Supabase.instance.client;
      var query = supabase.from('merchant_catalog_items').select();

      if (barcode != null && barcode.isNotEmpty) {
        query = query.eq('barcode', barcode);
      } else if (merchantName != null && rawItemKey != null) {
        query = query
            .ilike('merchant_name', merchantName.trim())
            .ilike('raw_item_key', rawItemKey.trim());
      } else {
        return null;
      }

      final List<dynamic> response = await query.limit(1);
      if (response.isEmpty) return null;

      final data = response.first as Map<String, dynamic>;
      return CatalogLookupResult(
        cleanName: data['clean_name'] as String? ?? 'Unknown Item',
        category: data['category'] as String?,
        source: data['source'] as String? ?? 'supabase_catalog',
      );
    } catch (e) {
      // Graceful fallback if Supabase is unconfigured, offline, or table missing
      return null;
    }
  }

  Future<CatalogLookupResult?> _lookupOpenFoodFacts(String barcode) async {
    try {
      final url =
          Uri.parse('https://world.openfoodfacts.org/api/v2/product/$barcode.json');
      final response = await http.get(
        url,
        headers: {
          'User-Agent': 'ReceiptVault - Android - Version 1.0 - https://github.com/seehatinder/receipt_vault_v2',
        },
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body) as Map<String, dynamic>;

      // OFF returns status 1 if found, 0 if not found
      if (data['status'] != 1) return null;

      final product = data['product'] as Map<String, dynamic>?;
      if (product == null) return null;

      final name = product['product_name_en'] as String? ??
          product['product_name'] as String?;

      if (name == null || name.trim().isEmpty) return null;

      final brands = product['brands'] as String?;

      // Attempt to map raw categories/tags to a concise category
      String? matchedCategory;
      final tags = product['categories_tags'] as List<dynamic>?;
      if (tags != null && tags.isNotEmpty) {
        final categoriesString = tags.join(' ').toLowerCase();
        if (categoriesString.contains('beverage') || categoriesString.contains('drink')) {
          matchedCategory = 'Groceries & Beverages';
        } else if (categoriesString.contains('snack')) {
          matchedCategory = 'Snacks';
        } else if (categoriesString.contains('dairy')) {
          matchedCategory = 'Dairy';
        } else {
          matchedCategory = 'Grocery';
        }
      }

      return CatalogLookupResult(
        cleanName: name.trim(),
        brand: brands?.trim(),
        category: matchedCategory,
        source: 'open_food_facts',
      );
    } catch (e) {
      // Return null on network error, timeout, or parse failure
      return null;
    }
  }
}
