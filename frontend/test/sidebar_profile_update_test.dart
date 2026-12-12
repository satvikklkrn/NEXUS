import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:vyapora/core/app_strings.dart';
import 'package:vyapora/data/local/vyapora_db_indexeddb.dart';
import 'package:vyapora/domain/models/phase2_models.dart';
import 'package:vyapora/domain/services/backup_service.dart';

void main() {
  test('Supplier Khata stays strictly separate from Customer Khata', () async {
    final db = IndexedDbVyaporaDatabase(
      dbName: 'sup_cust_sep_test',
      idbFactory: newIdbFactoryMemory(),
    );
    await db.init();

    final cust = await db.customers.add(
      name: 'Customer A',
      phone: '+91 98000 00001',
      openingBalance: 1000.0,
    );
    final sup = await db.suppliers.add(
      name: 'Supplier B',
      phone: '+91 98000 00002',
      openingPayable: 400.0,
    );

    await db.suppliers.recordPurchase(
      supplierId: sup.id,
      amount: 600.0,
      paymentMethod: 'credit',
    );
    await db.suppliers.recordPayment(
      supplierId: sup.id,
      amount: 250.0,
      paymentMethod: 'upi',
    );

    final reloadedSup = await db.suppliers.getById(sup.id);
    final reloadedCust = await db.customers.getById(cust.id);
    expect(reloadedSup?.payableBalance, 750.0); // 400 + 600 - 250
    expect(reloadedCust?.outstandingBalance, 1000.0); // untouched!

    await db.close();
  });

  test('Backup JSON & CSV contain real records and restore cleanly', () async {
    final shared = newIdbFactoryMemory();
    final db1 = IndexedDbVyaporaDatabase(dbName: 'backup_src', idbFactory: shared);
    await db1.init();

    await db1.customers.add(name: 'Asha', phone: '+91 98201 11223', openingBalance: 300.0);
    await db1.suppliers.add(name: 'Mandi Co', phone: '+91 98201 99999', openingPayable: 500.0);
    await db1.inventory.add(
      name: 'Tea 500g',
      sku: 'TEA-1',
      category: 'Beverages',
      sellingPrice: 250.0,
      currentStock: 12,
      lowStockThreshold: 4,
      unit: 'pack',
    );

    final jsonBackup = await BackupService(db1).buildJsonBackup();
    final csvBackup = await BackupService(db1).buildCsvBackup();
    expect(csvBackup, contains('CUSTOMER'));
    expect(csvBackup, contains('SUPPLIER'));
    expect(csvBackup, contains('INVENTORY'));

    final db2 = IndexedDbVyaporaDatabase(dbName: 'backup_dst', idbFactory: newIdbFactoryMemory());
    await db2.init();
    final restored = await BackupService(db2).restoreFromJson(jsonBackup);
    expect(restored.customersRestored, 1);
    expect(restored.suppliersRestored, 1);
    expect(restored.productsRestored, 1);

    await db1.close();
    await db2.close();
  });

  test('Multi-device team invites, permissions, revoke & history audit + profile/language/theme persistence', () async {
    final shared = newIdbFactoryMemory();
    var db = IndexedDbVyaporaDatabase(dbName: 'team_profile_test', idbFactory: shared);
    await db.init();

    final member = await db.team.inviteMember(
      name: 'Rohan Staff',
      phone: '+91 97000 11111',
      role: 'staff',
      relationship: 'staff',
      deviceName: 'Counter Tablet',
      canManageFinance: false,
      canManageSettings: false,
    );
    expect((await db.team.getMembers()).length, 1);

    await db.team.revokeAccess(member.id);
    expect((await db.team.getMembers()).first.status, 'revoked');

    final hist = await db.history.getHistory();
    expect(hist.any((h) => h.actionType == 'team_member_invited'), isTrue);
    expect(hist.any((h) => h.actionType == 'team_access_revoked'), isTrue);

    // Save profile photo, language ('kn'), dark theme
    final fakePng = base64Encode([137, 80, 78, 71, 13, 10, 26, 10]);
    await db.settings.save(
      MerchantSettings.defaults.copyWith(
        businessName: 'Hubballi Mart',
        profilePhotoBase64: fakePng,
        languageCode: 'kn',
        isDarkMode: true,
      ),
    );

    // Restart simulation
    await db.close();
    db = IndexedDbVyaporaDatabase(dbName: 'team_profile_test', idbFactory: shared);
    await db.init();

    final loaded = await db.settings.load();
    expect(loaded.businessName, 'Hubballi Mart');
    expect(loaded.profilePhotoBase64, fakePng);
    expect(loaded.languageCode, 'kn');
    expect(loaded.isDarkMode, isTrue);
    expect(const AppStrings('kn').t('collection'), contains('ವಸೂಲಿ'));
    expect(const AppStrings('hi').t('settings'), contains('सेटिंग्स'));

    await db.close();
  });
}

