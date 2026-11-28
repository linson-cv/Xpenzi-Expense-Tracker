part of '../tables.dart';

extension WalletQueries on FinanceDatabase {
  Future<List<String?>> getUniqueCurrenciesFromWallets() {
    final query = selectOnly(wallets, distinct: true)
      ..addColumns([wallets.currency])
      ..where(wallets.currency.isNotNull());

    return query.map((row) => row.read(wallets.currency)).get();
  }

  (Stream<List<TransactionWallet>>, Future<List<TransactionWallet>>)
      getAllPinnedWallets(HomePageWidgetDisplay homePageWidgetDisplay) {
    final query = (select(wallets)
      ..where((tbl) => tbl.homePageWidgetDisplay
          .contains(homePageWidgetDisplay.index.toString()))
      ..orderBy([(b) => OrderingTerm.asc(b.order)]));
    return (query.watch(), query.get());
  }

  Stream<TransactionWallet> getWallet(String walletPk) {
    return (select(wallets)..where((w) => w.walletPk.equals(walletPk)))
        .watchSingle();
  }

  Stream<AllWallets> watchAllWalletsIndexed() {
    return (select(wallets)..orderBy([(w) => OrderingTerm.asc(w.order)]))
        .watch()
        .map((wallets) {
      Map<String, TransactionWallet> indexedByPk = {
        for (TransactionWallet wallet in wallets) wallet.walletPk: wallet,
      };
      return AllWallets(
        list: wallets,
        indexedByPk: indexedByPk,
      );
    });
  }

  Stream<List<TransactionWallet>> watchAllWallets(
      {String? searchFor, int? limit, int? offset}) {
    return (select(wallets)
          ..where((w) => (searchFor == null
              ? const Constant(true)
              : w.name.collate(Collate.noCase).like("%$searchFor%")))
          ..orderBy([(w) => OrderingTerm.asc(w.order)])
          ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET))
        .watch();
  }

  Stream<List<WalletWithDetails>> watchAllWalletsWithDetails(
      {String? searchFor,
      HomePageWidgetDisplay? homePageWidgetDisplay,
      bool mergeLikeCurrencies = false}) {
    JoinedSelectStatement<HasResultSet, dynamic> query;
    final totalCount = transactions.transactionPk.count();
    final totalSpent =
        transactions.amount.sum(filter: transactions.paid.equals(true));
    query = (select(wallets)
          ..where((w) => ((homePageWidgetDisplay != null
                  ? w.homePageWidgetDisplay
                      .contains(homePageWidgetDisplay.index.toString())
                  : const Constant(true)) &
              (searchFor == null
                  ? const Constant(true)
                  : w.name
                      .collate(Collate.noCase)
                      .like("%$searchFor%"))))
          ..orderBy([(w) => OrderingTerm.asc(w.order)]))
        .join([
      leftOuterJoin(
          transactions, transactions.walletFk.equalsExp(wallets.walletPk)),
    ])
      // ..where(transactions.walletFk.isNull() |
      //     onlyShowIfFollowCustomPeriodCycle(
      //         transactions, homePageWidgetDisplay != null,
      //         cycleSettingsExtension: homePageWidgetDisplay ==
      //                 HomePageWidgetDisplay.WalletSwitcher
      //             ? "Wallets"
      //             : homePageWidgetDisplay == HomePageWidgetDisplay.WalletList
      //                 ? "WalletsList"
      //                 : ""))
      ..groupBy(mergeLikeCurrencies ? [wallets.currency] : [wallets.walletPk])
      ..addColumns([totalCount, totalSpent]);

    return query.watch().map((rows) => rows.map((row) {
          return WalletWithDetails(
            wallet: row.readTable(wallets),
            numberTransactions: row.read(totalCount),
            totalSpent: row.read(totalSpent),
          );
        }).toList());
  }

  Future<List<TransactionWallet>> getAllWallets({int? limit, int? offset}) {
    return (select(wallets)
          ..orderBy([(w) => OrderingTerm.asc(w.order)])
          ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET))
        .get();
  }

  Future<List<TransactionWallet>> getAllNewWallets(DateTime lastSynced) {
    return (select(wallets)
          ..where((tbl) =>
              tbl.dateTimeModified.isBiggerOrEqualValue(lastSynced) |
              tbl.dateTimeModified.isNull()))
        .get();
  }

  Future getAmountOfWallets() async {
    return (await select(budgets).get()).length;
  }

  Future moveWallet(String walletPk, int newPosition, int oldPosition) async {
    List<TransactionWallet> walletsList = await (select(wallets)
          ..orderBy([(w) => OrderingTerm.asc(w.order)]))
        .get();
    await batch((batch) {
      if (newPosition > oldPosition) {
        for (TransactionWallet wallet in walletsList) {
          batch.update(
            wallets,
            WalletsCompanion(
              order: Value(wallet.order - 1),
              dateTimeModified: Value(DateTime.now()),
            ),
            where: (w) =>
                w.walletPk.equals(wallet.walletPk) &
                w.order.isBiggerOrEqualValue(oldPosition) &
                w.order.isSmallerOrEqualValue(newPosition),
          );
        }
      } else {
        for (TransactionWallet wallet in walletsList) {
          batch.update(
            wallets,
            WalletsCompanion(
              order: Value(wallet.order + 1),
              dateTimeModified: Value(DateTime.now()),
            ),
            where: (w) =>
                w.walletPk.equals(wallet.walletPk) &
                w.order.isBiggerOrEqualValue(newPosition) &
                w.order.isSmallerOrEqualValue(oldPosition),
          );
        }
      }
      batch.update(
        wallets,
        WalletsCompanion(
          order: Value(newPosition),
          dateTimeModified: Value(DateTime.now()),
        ),
        where: (w) => w.walletPk.equals(walletPk),
      );
    });
  }

  Future<bool> shiftWallets(int direction, int pastIndexIncluding) async {
    List<TransactionWallet> walletsList = await (select(wallets)
          ..orderBy([(b) => OrderingTerm.asc(b.order)]))
        .get();
    if (direction == -1 || direction == 1) {
      for (TransactionWallet wallet in walletsList) {
        await (update(wallets)
              ..where(
                (w) =>
                    w.order.isBiggerOrEqualValue(pastIndexIncluding) &
                    w.walletPk.equals(wallet.walletPk),
              ))
            .write(
          WalletsCompanion(
            order: Value(wallet.order + direction),
            dateTimeModified: Value(DateTime.now()),
          ),
        );
      }
    } else {
      return false;
    }
    return true;
  }

  //create or update a new wallet
  Future<int> createOrUpdateWallet(TransactionWallet wallet,
      {DateTime? customDateTimeModified, bool insert = false}) {
    wallet = wallet.copyWith(name: wallet.name.trim());
    wallet = wallet.copyWith(
        dateTimeModified: Value(customDateTimeModified ?? DateTime.now()));
    WalletsCompanion companionToInsert = wallet.toCompanion(true);

    if (insert) {
      // Use auto incremented ID when inserting
      companionToInsert = companionToInsert.copyWith(
        walletPk: const Value.absent(),
        homePageWidgetDisplay: Value(defaultWalletHomePageWidgetDisplay),
      );
    }

    return into(wallets)
        .insert((companionToInsert), mode: InsertMode.insertOrReplace);
  }

  Future<TransactionWallet?> getRelatingWallet(String searchFor) async {
    Future<TransactionWallet?> getCategory(
            Expression<bool> nameMatching) async =>
        (await (select(wallets)
                  ..where((w) => nameMatching)
                  ..limit(1)
                  ..orderBy([(w) => OrderingTerm.desc(w.order)]))
                .get())
            .firstOrNull;

    TransactionWallet? wallet;
    wallet = await getCategory(wallets.name.equals(searchFor));
    wallet ??= await getCategory(
          wallets.name.lower().trim().equals(searchFor.toLowerCase().trim()));
    wallet ??= await getCategory(
          wallets.name.collate(Collate.noCase).like("%$searchFor%"));
    return wallet;
  }

  Future<bool> fixOrderWallets() async {
    List<TransactionWallet> walletsList = await (select(wallets)
          ..orderBy([(t) => OrderingTerm.asc(t.order)]))
        .get();
    bool requiresUpdate = false;
    for (int i = 0; i < walletsList.length; i++) {
      if (walletsList[i].order != i && requiresUpdate == false) {
        requiresUpdate = true;
      }
      walletsList[i] = walletsList[i].copyWith(
        order: i,
        // Don't update the dateTimeModified, opening the page will cause them all to have a new dateTimeModified... when something was actually not modified
        // dateTimeModified: Value(DateTime.now()),
      );
    }
    if (requiresUpdate) {
      print("Fixing order for wallets");
      await batch((batch) {
        batch.insertAll(wallets, walletsList, mode: InsertMode.replace);
      });
    }
    return true;
  }

  Future<TransactionWallet> getWalletFromRowId(int rowId) {
    return (select(wallets)..where((w) => w.rowId.equals(rowId))).getSingle();
  }

  Future<bool> updateBatchWalletsOnly(
      List<TransactionWallet> walletsInserting) async {
    await batch((batch) {
      batch.insertAll(wallets, walletsInserting,
          mode: InsertMode.insertOrReplace);
    });
    return true;
  }

  // get wallet given name
  Future<TransactionWallet> getWalletInstanceGivenName(String name) async {
    return (await (select(wallets)..where((w) => w.name.equals(name))).get())
        .first;
  }

  // get wallet given name, to lower and trim
  Future<TransactionWallet> getWalletInstanceGivenNameTrim(String name) async {
    return (await (select(wallets)
              ..where((w) =>
                  w.name.lower().trim().equals(name.toLowerCase().trim())))
            .get())
        .first;
  }

  // get wallet given id
  Future<TransactionWallet> getWalletInstance(String walletPk) {
    return (select(wallets)..where((w) => w.walletPk.equals(walletPk)))
        .getSingle();
  }

  Future<TransactionWallet?> getWalletInstanceOrNull(String walletPk) {
    return (select(wallets)..where((w) => w.walletPk.equals(walletPk)))
        .getSingleOrNull();
  }

  //delete wallet given key
  Future deleteWallet(String walletPk, int order) async {
    TransactionWallet? newPrimaryCandidate;

    if (walletPk == "0") {
      newPrimaryCandidate = (await (select(wallets)
                ..where((w) => w.walletPk.isNotValue("0"))
                ..orderBy([(w) => OrderingTerm.asc(w.order)]))
              .get())
          .firstOrNull;
      if (newPrimaryCandidate == null) {
        throw "Can't find another wallet to make default";
      }
    }

    if (appStateSettings["selectedWalletPk"] == walletPk) {
      setPrimaryWallet("0");
    }
    await database.deleteWalletsTransactions(walletPk);
    await database.shiftWallets(-1, order);
    await createDeleteLog(DeleteLogType.TransactionWallet, walletPk);
    await (delete(wallets)..where((w) => w.walletPk.equals(walletPk))).go();

    if (newPrimaryCandidate != null && walletPk == "0") {
      await convertToPrimaryWallet(newPrimaryCandidate);
    }

    return;
  }

  Future convertToPrimaryWallet(TransactionWallet sourceWallet) async {
    // If the source if the main wallet (we cannot delete it)
    // Move transactions the other way and update parameters if moving to main wallet

    // Update the primary wallet to match old, create an entirely new wallet copy under "0"
    await database
        .createOrUpdateWallet(sourceWallet.copyWith(walletPk: "0")); // "0"
    // Force move transactions over from old to new "0"
    await database.transferTransactionsOnly(sourceWallet.walletPk, "0");
    // Delete the duplicate, the old
    await database.deleteWallet(sourceWallet.walletPk, sourceWallet.order);
    await database.fixOrderWallets();
  }

  Expression<bool> onlyShowBasedOnWalletFks(
      $TransactionsTable tbl, List<String>? walletFks) {
    return (walletFks != null && walletFks.isNotEmpty
        ? tbl.walletFk.isIn(walletFks)
        : const Constant(true));
  }

  Stream<TotalWithCount?> watchTotalWithCountOfWallet({
    bool? isIncome,
    DateTime? startDate,
    required AllWallets allWallets,
    bool followCustomPeriodCycle = false,
    String cycleSettingsExtension = "",
    SearchFilters? searchFilters,
    DateTimeRange? forcedDateTimeRange,
    bool includeBalanceCorrection = false,
    bool onlyIncomeAndExpense = false, //Remove loan and balance corrections
    bool useAbsoluteSum = false,
  }) {
    // we have to convert currencies to account for all wallets
    List<Stream<TotalWithCount?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt = useAbsoluteSum
          ? transactions.amount
              .abs()
              .sum(filter: transactions.paid.equals(true))
          : transactions.amount.sum(filter: transactions.paid.equals(true));
      final totalCount = transactions.transactionPk.count();
      final query = selectOnly(transactions)
        ..addColumns([totalAmt, totalCount])
        ..where(onlyShowIfFollowsSearchFilters(
              transactions,
              searchFilters,
              joinedWithSubcategoriesTable: null,
              joinedWithCategories: false,
              joinedWithBudgets: false,
              joinedWithObjectives: false,
              joinedWithObjectiveLoans: null,
            ) &
            transactions.walletFk.equals(wallet.walletPk) &
            (onlyShowIfNotBalanceCorrection(transactions, isIncome) |
                Constant(includeBalanceCorrection)) &
            onlyShowIfOnlyExpenseAndIncome(transactions, onlyIncomeAndExpense) &
            onlyShowIfFollowCustomPeriodCycle(
              transactions,
              followCustomPeriodCycle,
              cycleSettingsExtension: cycleSettingsExtension,
              forcedDateTimeRange: forcedDateTimeRange,
            ) &
            onlyShowBasedOnTimeRange(transactions, startDate, null, null) &
            evaluateIfNull(
                transactions.income.equals(isIncome ?? true), isIncome, true) &
            onlyShowBasedOnIncome(transactions, isIncome));
      mergedStreams.add(query
          .map((row) => TotalWithCount(
              total: (row.read(totalAmt) ?? 0) *
                  (amountRatioToPrimaryCurrency(allWallets, wallet.currency)),
              count: row.read(totalCount) ?? 0))
          .watchSingle());
    }
    return totalTotalWithCountStream(mergedStreams);
  }

  Stream<double?> watchTotalOfWalletNoConversion(
    String walletPk, {
    bool? isIncome,
    DateTime? startDate,
  }) {
    final totalAmt =
        transactions.amount.sum(filter: transactions.paid.equals(true));
    final query = selectOnly(transactions)
      ..addColumns([totalAmt])
      ..where((startDate == null
              ? const Constant(true)
              : transactions.dateCreated.isBiggerThanValue(startDate)) &
          (isIncome == null
              ? const Constant(true)
              : isIncome == true
                  ? transactions.income.equals(true)
                  : transactions.income.equals(false)) &
          transactions.walletFk.equals(walletPk) &
          onlyShowIfNotBalanceCorrection(transactions, isIncome));
    return query.map((row) => row.read(totalAmt)).watchSingleOrNull();
  }

  Future<List<int?>> getTotalCountOfWallets() async {
    final totalCount = wallets.walletPk.count();
    final query = selectOnly(wallets)..addColumns([totalCount]);
    return query.map((row) => row.read(totalCount)).get();
  }
}
