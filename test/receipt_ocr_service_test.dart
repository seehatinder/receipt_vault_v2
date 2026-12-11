import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_vault_v2/data/services/receipt_ocr_service.dart';

void main() {
  const service = ReceiptOcrService();

  test('uses the paid card amount in preference to the receipt total', () {
    final visa = service.parseRawText('''
FRESH MARKET
APPLES 71.00
SUBTOTAL 71.00
TAX 10.33
TOTAL 78.00
VISA 81.33
''');
    final amountPaid = service.parseRawText('''
LOCAL STORE
ITEM ONE 40.00
SUBTOTAL 40.00
AMOUNT PAID \$45.20
''');

    expect(visa.total, 81.33);
    expect(amountPaid.total, 45.20);
  });

  test('reads a total amount printed on the following line', () {
    final parsed = service.parseRawText('''
CORNER SHOP
COFFEE 127.07
TOTAL
\$127.07
''');

    expect(parsed.total, 127.07);
  });

  test('parses currency-formatted paid values and repairs a zero total', () {
    final formatted = service.parseRawText('''
MARKET
AMOUNT PAID
CAD 1,234.56
''');
    final zeroTotal = service.parseRawText('''
MARKET
APPLES 3.00
BREAD 2.50
HST 0.66
TOTAL \$0.00
''');

    expect(formatted.total, 1234.56);
    expect(zeroTotal.total, 6.16);
  });

  test('calculates total from line items and tax when no total is printed', () {
    final parsed = service.parseRawText('''
FRESH MARKET
APPLES 3.00
BREAD 2.50
HST \$0.66
''');

    expect(parsed.subtotal, 5.50);
    expect(parsed.tax, 0.66);
    expect(parsed.total, 6.16);
  });
}
