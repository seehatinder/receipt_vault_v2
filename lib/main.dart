import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:receipt_vault_v2/app/router.dart';
import 'package:receipt_vault_v2/app/theme.dart';

void main() {
  runApp(const ProviderScope(child: ReceiptVaultApp()));
}

class ReceiptVaultApp extends StatelessWidget {
  const ReceiptVaultApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'ReceiptVault',
      theme: AppTheme.light,
      routerConfig: appRouter,
    );
  }
}
