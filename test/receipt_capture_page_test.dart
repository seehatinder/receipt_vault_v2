import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_vault_v2/features/receipts/presentation/receipt_capture_page.dart';

void main() {
  testWidgets('capture actions fit in a narrow single-row dock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: ReceiptCapturePage())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Single'), findsOneWidget);
    expect(find.text('Multiple'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    expect(find.text('PDF / Invoice'), findsOneWidget);
    expect(find.text('Auto-Crop'), findsOneWidget);
    expect(find.text('Align Store Logo Here'), findsOneWidget);
    expect(find.text('Retry Camera'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
