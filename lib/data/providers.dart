import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:receipt_vault_v2/data/database/app_database.dart';
import 'package:receipt_vault_v2/data/repositories/family_repository.dart';
import 'package:receipt_vault_v2/data/repositories/profile_repository.dart';
import 'package:receipt_vault_v2/data/repositories/receipt_repository.dart';
import 'package:receipt_vault_v2/data/services/merchant_logo_service.dart';
import 'package:receipt_vault_v2/features/receipts/providers/receipt_search_provider.dart';

final merchantLogoServiceProvider = Provider<MerchantLogoService>((ref) {
  return const MerchantLogoService();
});

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase();
  ref.onDispose(database.close);
  return database;
});

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return ProfileRepository(ref.watch(appDatabaseProvider));
});

final familyRepositoryProvider = Provider<FamilyRepository>((ref) {
  return FamilyRepository(ref.watch(appDatabaseProvider));
});

final receiptRepositoryProvider = Provider<ReceiptRepository>((ref) {
  return ReceiptRepository(ref.watch(appDatabaseProvider));
});

final userProfileProvider = StreamProvider<UserProfile?>((ref) {
  return ref.watch(profileRepositoryProvider).watchUserProfile();
});

final familyGroupProvider = StreamProvider<FamilyGroup?>((ref) {
  return ref.watch(familyRepositoryProvider).watchFamilyGroup();
});

final familyMembersProvider = StreamProvider.family<List<FamilyMember>, String>(
  (ref, groupId) {
    return ref.watch(familyRepositoryProvider).watchFamilyMembers(groupId);
  },
);

final receiptsStreamProvider = StreamProvider<List<ReceiptWithDetails>>((ref) {
  return ref.watch(receiptRepositoryProvider).watchAllReceipts();
});

final deletedReceiptsStreamProvider = StreamProvider<List<ReceiptWithDetails>>((
  ref,
) {
  return ref.watch(receiptRepositoryProvider).watchDeletedReceipts();
});

final trashRetentionDaysProvider = StreamProvider<int>((ref) {
  return ref.watch(receiptRepositoryProvider).watchTrashRetentionDays();
});

final autoSaveReceiptProvider = StreamProvider<bool>((ref) {
  return ref.watch(receiptRepositoryProvider).watchAutoSaveReceipt();
});

final multiReceiptScanProvider = StreamProvider<bool>((ref) {
  return ref.watch(receiptRepositoryProvider).watchMultiReceiptScan();
});

final hasCompletedProfileSetupProvider = StreamProvider<bool>((ref) {
  return ref.watch(receiptRepositoryProvider).watchHasCompletedProfileSetup();
});

final purgeExpiredDeletedReceiptsProvider = FutureProvider<void>((ref) async {
  final retentionDays = await ref.watch(trashRetentionDaysProvider.future);
  await ref
      .watch(receiptRepositoryProvider)
      .purgeExpiredDeletedReceipts(retentionDays);
});

final filteredReceiptsProvider = Provider<List<ReceiptWithDetails>>((ref) {
  final receipts = ref.watch(receiptsStreamProvider).valueOrNull ?? const [];
  final filter = ref.watch(receiptSearchFilterProvider);
  return applyReceiptSearchFilter(receipts, filter);
});

final distinctMerchantsProvider = StreamProvider<List<String>>((ref) {
  return ref.watch(receiptRepositoryProvider).watchDistinctMerchants();
});

final receiptDetailProvider =
    StreamProvider.family<ReceiptWithDetails?, String>((ref, receiptId) {
      return ref.watch(receiptRepositoryProvider).watchReceiptById(receiptId);
    });

final storageStatsProvider = StreamProvider<StorageStats>((ref) {
  return ref.watch(receiptRepositoryProvider).watchStorageStats();
});

final receiptCategoriesProvider = StreamProvider<List<Category>>((ref) {
  return ref
      .watch(appDatabaseProvider)
      .select(ref.watch(appDatabaseProvider).categories)
      .watch();
});
