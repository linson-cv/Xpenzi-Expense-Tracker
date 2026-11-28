part of '../tables.dart';

extension SyncSettingsQueries on FinanceDatabase {
  // Migration history
  // Use the line with global schema version
  // git log -p -L 22,22:lib\database\tables.dart

  // -int schemaVersionGlobal = 31;
  // +int schemaVersionGlobal = 33;
  // commit 2c8e50bbee8d8f75e2d537ab8ee28d1a2bb288c5
  // Tue Mar 21 02:22:21 2023 -0400

  // -int schemaVersionGlobal = 33;
  // +int schemaVersionGlobal = 34;
  // commit 812c0ada7ec346970d21e711d46f4fa11967b951
  // Tue Apr 25 01:18:51 2023 -0400

  // -int schemaVersionGlobal = 34;
  // +int schemaVersionGlobal = 35;
  // commit 339d6662acc413b03f0fdfbd828c6bca95897f17
  // Sun Jun 18 17:50:44 2023 -0400

  // -int schemaVersionGlobal = 35;
  // +int schemaVersionGlobal = 36;
  // commit 867daa0847f43c504b6a9b75f5613eb4d5b0fc71
  // Mon Jun 26 02:03:47 2023 -0400

  // -int schemaVersionGlobal = 36;
  // +int schemaVersionGlobal = 37;
  // Thu Aug 10 18:40:26 2023 -0400
  // commit c5099cd91c20d05d84bb271e87ca051f55080665

  // -int schemaVersionGlobal = 37;
  // +int schemaVersionGlobal = 38;
  // Sat Aug 12 03:26:31 2023 -0400
  // commit 3b1e604950ec04eba0a545991ba743954156246e

  Future<void> deleteEverything() {
    return transaction(() async {
      await delete(categoryBudgetLimits).go();
      await delete(transactions).go();
      await delete(budgets).go();
      await delete(objectives).go();
      await delete(associatedTitles).go();
      await delete(scannerTemplates).go();
      await delete(deleteLogs).go();
      await delete(categories).go();
      await delete(wallets).go();
      await delete(appSettings).go();
      for (final table in allTables) {
        await delete(table).go();
      }
    });
  }

  Future<void> clearTransactionsOnly() {
    return transaction(() async {
      await delete(transactions).go();
      await delete(deleteLogs).go();
    });
  }

  Future<List<DeleteLog>> getAllNewDeleteLogs(DateTime lastSynced) async {
    return (select(deleteLogs)
          ..where(
              (tbl) => tbl.dateTimeModified.isBiggerOrEqualValue(lastSynced)))
        .get();
  }

  Future<List<DeleteLog>> getAllDeleteLogs() async {
    return select(deleteLogs).get();
  }

  Future<bool> createDeleteLog(DeleteLogType type, String deletedPk,
      {Transaction? transaction}) async {
    if (type == DeleteLogType.Transaction) {
      Transaction? transactionToDelete =
          await database.tryGetTransactionFromPk(deletedPk);
      if (transactionToDelete != null) {
        addTransactionToRecentlyDeleted(transactionToDelete, save: true);
      }
    }
    await into(deleteLogs).insert(
      DeleteLogsCompanion.insert(
        type: type,
        entryPk: deletedPk,
        dateTimeModified: Value(DateTime.now()),
      ),
    );
    // print((await getAllDeleteLogs()).length);
    return true;
  }

  Future<bool> createDeleteLogs(
      DeleteLogType type, List<String> deletedPks) async {
    List<DeleteLogsCompanion> deleteLogsToInsert = [];
    Map<String, Transaction?> fetchedTransactions = {};

    await Future.wait(deletedPks.map((deletePk) async {
      deleteLogsToInsert.add(
        DeleteLogsCompanion.insert(
          type: type,
          entryPk: deletePk,
          dateTimeModified: Value(DateTime.now()),
        ),
      );
      if (type == DeleteLogType.Transaction) {
        Transaction? transactionToDelete =
            await database.tryGetTransactionFromPk(deletePk);
        fetchedTransactions[deletePk] = transactionToDelete;
      }
    }));

    fetchedTransactions.forEach((deletePk, transactionToDelete) {
      if (transactionToDelete != null) {
        addTransactionToRecentlyDeleted(transactionToDelete, save: false);
      }
    });
    saveRecentlyDeletedTransactions();

    await database.batch((batch) {
      batch.insertAll(deleteLogs, deleteLogsToInsert, mode: InsertMode.replace);
    });

    return true;
  }

  //Overwrite settings entry, it will always have id 0
  Future<int> createOrUpdateSettings(AppSetting setting) {
    return into(appSettings).insertOnConflictUpdate(setting);
  }

  Future<AppSetting> getSettings() {
    return (select(appSettings)..where((s) => s.settingsPk.equals(0)))
        .getSingle();
  }

  // ************************************************************
  // The following functions should only be used for data sync
  // Unless another use case makes sense
  // These are also not logged into the Delete log!
  // ************************************************************

  Future<bool> processSyncLogs(List<SyncLog> syncLogs) async {
    // We want InsertMode.insertOrReplace because
    // if null values are inserted we want to overwrite it with a null
    // For example when a transactions subCategoryPk is set to null
    // We need to set it to null, nt keep the default when syncing!

    syncLogs.sort(
        (a, b) => a.transactionDateTime!.compareTo(b.transactionDateTime!));

    await batch((batch) {
      for (SyncLog syncLog in syncLogs) {
        if (syncLog.deleteLogType != null) {
          print("Sync Log: Deleting ${syncLog.deleteLogType} ${syncLog.pk}");
        } else if (syncLog.updateLogType != null) {
          String name = "";
          try {
            name = syncLog.itemToUpdate?.title;
          } catch (e) {}
          try {
            name = syncLog.itemToUpdate?.name;
          } catch (e) {}
          print(
            "Sync Log: Creating ${syncLog.updateLogType} $name",
          );
        }

        if (syncLog.deleteLogType == DeleteLogType.TransactionWallet) {
          batch.deleteWhere(
            wallets,
            (tbl) =>
                tbl.walletPk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
        } else if (syncLog.deleteLogType == DeleteLogType.TransactionCategory) {
          batch.deleteWhere(
            categories,
            (tbl) =>
                tbl.categoryPk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
        } else if (syncLog.deleteLogType == DeleteLogType.Budget) {
          batch.deleteWhere(
            budgets,
            (tbl) =>
                tbl.budgetPk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
        } else if (syncLog.deleteLogType == DeleteLogType.CategoryBudgetLimit) {
          batch.deleteWhere(
            categoryBudgetLimits,
            (tbl) =>
                tbl.categoryLimitPk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
        } else if (syncLog.deleteLogType == DeleteLogType.Transaction) {
          batch.deleteWhere(
            transactions,
            (tbl) =>
                tbl.transactionPk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
        } else if (syncLog.deleteLogType ==
            DeleteLogType.TransactionAssociatedTitle) {
          batch.deleteWhere(
            associatedTitles,
            (tbl) =>
                tbl.associatedTitlePk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
        } else if (syncLog.deleteLogType == DeleteLogType.ScannerTemplate) {
          batch.deleteWhere(scannerTemplates,
              (tbl) => tbl.scannerTemplatePk.equals(syncLog.pk));
        } else if (syncLog.deleteLogType == DeleteLogType.Objective) {
          batch.deleteWhere(
            objectives,
            (tbl) =>
                tbl.objectivePk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
        } else if (syncLog.updateLogType == UpdateLogType.TransactionWallet) {
          batch.update(
            wallets,
            syncLog.itemToUpdate,
            where: (tbl) =>
                tbl.walletPk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
          batch.insert(wallets, syncLog.itemToUpdate,
              mode: InsertMode.insertOrReplace);
        } else if (syncLog.updateLogType == UpdateLogType.TransactionCategory) {
          batch.update(
            categories,
            syncLog.itemToUpdate,
            where: (tbl) =>
                tbl.categoryPk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
          batch.insert(categories, syncLog.itemToUpdate,
              mode: InsertMode.insertOrReplace);
        } else if (syncLog.updateLogType == UpdateLogType.Budget) {
          batch.update(
            budgets,
            syncLog.itemToUpdate,
            where: (tbl) =>
                tbl.budgetPk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
          batch.insert(budgets, syncLog.itemToUpdate,
              mode: InsertMode.insertOrReplace);
        } else if (syncLog.updateLogType == UpdateLogType.CategoryBudgetLimit) {
          batch.update(
            categoryBudgetLimits,
            syncLog.itemToUpdate,
            where: (tbl) =>
                tbl.categoryLimitPk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
          batch.insert(categoryBudgetLimits, syncLog.itemToUpdate,
              mode: InsertMode.insertOrReplace);
        } else if (syncLog.updateLogType == UpdateLogType.Transaction) {
          batch.update(
            transactions,
            syncLog.itemToUpdate,
            where: (tbl) =>
                tbl.transactionPk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
          batch.insert(transactions, syncLog.itemToUpdate,
              mode: InsertMode.insertOrReplace);
        } else if (syncLog.updateLogType ==
            UpdateLogType.TransactionAssociatedTitle) {
          batch.update(
            associatedTitles,
            syncLog.itemToUpdate,
            where: (tbl) =>
                tbl.associatedTitlePk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
          batch.insert(associatedTitles, syncLog.itemToUpdate,
              mode: InsertMode.insertOrReplace);
        } else if (syncLog.updateLogType == UpdateLogType.ScannerTemplate) {
          batch.update(
            scannerTemplates,
            syncLog.itemToUpdate,
            where: (tbl) =>
                tbl.scannerTemplatePk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
          batch.insert(scannerTemplates, syncLog.itemToUpdate,
              mode: InsertMode.insertOrReplace);
        } else if (syncLog.updateLogType == UpdateLogType.Objective) {
          batch.update(
            objectives,
            syncLog.itemToUpdate,
            where: (tbl) =>
                tbl.objectivePk.equals(syncLog.pk) &
                tbl.dateTimeModified.isSmallerThanValue(
                  syncLog.transactionDateTime ?? DateTime.now(),
                ),
          );
          batch.insert(objectives, syncLog.itemToUpdate,
              mode: InsertMode.insertOrReplace);
        }
      }
    });
    return true;
  }

  Future deleteDeleteLog(String deleteLogPk) async {
    return (delete(deleteLogs)..where((t) => t.deleteLogPk.equals(deleteLogPk)))
        .go();
  }

  // when a change is made we can listen to it, debounce and sync after debounce timer
  // this is handled in navigationFramework
  Stream<dynamic> watchAllForAutoSync() {
    StreamGroup streamGroup = StreamGroup<dynamic>();
    streamGroup.add(select(transactions).watch());
    streamGroup.add(select(categories).watch());
    streamGroup.add(select(wallets).watch());
    streamGroup.add(select(budgets).watch());
    streamGroup.add(select(categoryBudgetLimits).watch());
    streamGroup.add(select(associatedTitles).watch());
    streamGroup.add(select(objectives).watch());
    streamGroup.add(select(scannerTemplates).watch());
    return streamGroup.stream;
  }

  Future<int> deleteAllDeleteLogs() async {
    return await delete(deleteLogs).go();
  }

  Stream<List<DeleteLog>> watchAllDeleteLogs() {
    return (select(deleteLogs)).watch();
  }

  Future<int> fixTransactionPolarity() async {
    List<Transaction> allTransactions = await (select(transactions)).get();
    List<Transaction> transactionsToUpdate = [];
    for (Transaction transaction in allTransactions) {
      double newAmount =
          transaction.amount.abs() * (transaction.income ? 1 : -1);
      if (transaction.amount != newAmount) {
        transactionsToUpdate.add(transaction.copyWith(
            amount: newAmount, dateTimeModified: Value(DateTime.now())));
      }
    }
    await updateBatchTransactionsOnly(transactionsToUpdate);
    return transactionsToUpdate.length;
  }

  Future<int> capitalizeFirst() async {
    List<Transaction> allTransactions = await (select(transactions)).get();
    List<Transaction> transactionsToUpdate = [];
    for (Transaction transaction in allTransactions) {
      String newName = transaction.name.capitalizeFirst;
      if (transaction.name != newName) {
        transactionsToUpdate.add(transaction.copyWith(
            name: newName, dateTimeModified: Value(DateTime.now())));
      }
    }
    await updateBatchTransactionsOnly(transactionsToUpdate);
    return transactionsToUpdate.length;
  }
}
