part of '../tables.dart';

extension ObjectiveQueries on FinanceDatabase {
  (Stream<List<Objective>>, Future<List<Objective>>) getAllPinnedObjectives(
      {int? limit,
      int? offset,
      required ObjectiveType objectiveType,
      bool? showDifferenceLoans}) {
    final query = (select(objectives)
      ..where((tbl) =>
          (showDifferenceLoans == null
              ? const Constant(true)
              : getIsDifferenceOnlyLoanFromTable(tbl)
                  .equals(showDifferenceLoans)) &
          tbl.type.equals(objectiveType.index) &
          tbl.pinned.equals(true))
      ..orderBy([(b) => OrderingTerm.asc(b.order)])
      ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET));
    return (query.watch(), query.get());
  }

  Stream<Objective> getObjective(String objectivePk) {
    return (select(objectives)..where((o) => o.objectivePk.equals(objectivePk)))
        .watchSingle();
  }

  Future moveObjective(String objectivePk, int newPosition, int oldPosition,
      {required ObjectiveType objectiveType}) async {
    List<Objective> objectivesList = await (select(objectives)
          ..where((t) => t.type.equals(objectiveType.index))
          ..orderBy([(b) => OrderingTerm.asc(b.order)]))
        .get();

    await batch((batch) {
      if (newPosition > oldPosition) {
        for (Objective objective in objectivesList) {
          batch.update(
            objectives,
            ObjectivesCompanion(
              order: Value(objective.order - 1),
              dateTimeModified: Value(DateTime.now()),
            ),
            where: (b) =>
                b.objectivePk.equals(objective.objectivePk) &
                b.order.isBiggerOrEqualValue(oldPosition) &
                b.order.isSmallerOrEqualValue(newPosition),
          );
        }
      } else {
        for (Objective objective in objectivesList) {
          batch.update(
            objectives,
            ObjectivesCompanion(
              order: Value(objective.order + 1),
              dateTimeModified: Value(DateTime.now()),
            ),
            where: (b) =>
                b.objectivePk.equals(objective.objectivePk) &
                b.order.isBiggerOrEqualValue(newPosition) &
                b.order.isSmallerOrEqualValue(oldPosition),
          );
        }
      }
      batch.update(
        objectives,
        ObjectivesCompanion(
          order: Value(newPosition),
          dateTimeModified: Value(DateTime.now()),
        ),
        where: (b) => b.objectivePk.equals(objectivePk),
      );
    });
  }

  Future<bool> shiftObjectives(int direction, int pastIndexIncluding,
      {required ObjectiveType objectiveType}) async {
    List<Objective> objectivesList = await (select(objectives)
          ..where((t) => t.type.equals(objectiveType.index))
          ..orderBy([(b) => OrderingTerm.asc(b.order)]))
        .get();
    if (direction == -1 || direction == 1) {
      for (Objective objective in objectivesList) {
        await (update(objectives)
              ..where(
                (b) =>
                    b.order.isBiggerOrEqualValue(pastIndexIncluding) &
                    b.objectivePk.equals(objective.objectivePk),
              ))
            .write(
          ObjectivesCompanion(
            order: Value(objective.order + direction),
            dateTimeModified: Value(DateTime.now()),
          ),
        );
      }
    } else {
      return false;
    }
    return true;
  }

  Future<List<Objective>> getAllNewObjectives(DateTime lastSynced) {
    return (select(objectives)
          ..where((tbl) =>
              tbl.dateTimeModified.isBiggerOrEqualValue(lastSynced) |
              tbl.dateTimeModified.isNull()))
        .get();
  }

  //create or update a new objective
  Future<int> createOrUpdateObjective(Objective objective,
      {DateTime? customDateTimeModified, bool insert = false}) async {
    objective = objective.copyWith(name: objective.name.trim());
    objective = objective.copyWith(
        dateTimeModified: Value(customDateTimeModified ?? DateTime.now()));
    ObjectivesCompanion companionToInsert = objective.toCompanion(true);

    if (insert) {
      // Use auto incremented ID when inserting
      companionToInsert =
          companionToInsert.copyWith(objectivePk: const Value.absent());

      // Objective loans should always have offset of 0 when inserted for the first time
      if (objective.type == ObjectiveType.loan &&
          getIsDifferenceOnlyLoan(objective) == false) {
        companionToInsert = companionToInsert.copyWith(amount: const Value(0));
      }

      // If homepage section disabled and user added an objective, enable homepage section
      // if (appStateSettings[objective.type == ObjectiveType.goal
      //             ? "showObjectives"
      //             : "showObjectiveLoans"] ==
      //         false &&
      //     objective.pinned == true) {
      //   int amountObjectives =
      //       (await getAllObjectives(objectiveType: objective.type)).length;
      //   if (amountObjectives <= 0) {
      //     await updateSettings(
      //       objective.type == ObjectiveType.goal
      //           ? "showObjectives"
      //           : "showObjectiveLoans",
      //       true,
      //       updateGlobalState: false,
      //       pagesNeedingRefresh: [0],
      //     );
      //     await updateSettings(
      //       objective.type == ObjectiveType.goal
      //           ? "showObjectivesFullScreen"
      //           : "showObjectivesFullScreen",
      //       true,
      //       updateGlobalState: false,
      //       pagesNeedingRefresh: [0],
      //     );
      //   }
      // }
    }

    return into(objectives)
        .insert((companionToInsert), mode: InsertMode.insertOrReplace);
  }

  Future<bool> fixOrderObjectives(
      {required ObjectiveType objectiveType}) async {
    List<Objective> objectivesList = await (select(objectives)
          ..where((t) => t.type.equals(objectiveType.index))
          ..orderBy([(t) => OrderingTerm.asc(t.order)]))
        .get();
    bool requiresUpdate = false;
    for (int i = 0; i < objectivesList.length; i++) {
      if (objectivesList[i].order != i && requiresUpdate == false) {
        requiresUpdate = true;
      }
      objectivesList[i] = objectivesList[i].copyWith(
        order: i,
        // Don't update the dateTimeModified, opening the page will cause them all to have a new dateTimeModified... when something was actually not modified
        // dateTimeModified: Value(DateTime.now()),
      );
    }
    if (requiresUpdate) {
      print("Fixing order for objectives");
      await batch((batch) {
        batch.insertAll(objectives, objectivesList, mode: InsertMode.replace);
      });
    }
    return true;
  }

  Future<Objective> getObjectiveFromRowId(int rowId) {
    return (select(objectives)..where((t) => t.rowId.equals(rowId)))
        .getSingle();
  }

  Future<bool> updateBatchObjectivesOnly(
      List<Objective> objectivesInserting) async {
    await batch((batch) {
      batch.insertAll(objectives, objectivesInserting,
          mode: InsertMode.insertOrReplace);
    });
    return true;
  }

  Future<Objective> getObjectiveInstance(String objectivePk) async {
    final objective = await (select(objectives)..where((t) => t.objectivePk.equals(objectivePk)))
        .getSingleOrNull();
    if (objective != null) return objective;
    final first = await (select(objectives)..limit(1)).getSingleOrNull();
    if (first != null) return first;
    return Objective(
      objectivePk: objectivePk,
      name: "Default",
      colour: null,
      dateCreated: DateTime.now(),
      dateTimeModified: null,
      amount: 0,
      order: 0,
      walletFk: "0",
      endDate: null,
      income: false,
      pinned: false,
      archived: false,
      iconName: null,
      emojiIconName: null,
      type: ObjectiveType.goal,
    );
  }

  // getIsDifferenceOnlyLoan(objective)
  // This defines what a difference only loan can be
  Expression<bool> getIsDifferenceOnlyLoanFromTable($ObjectivesTable o) {
    if (appStateSettings["longTermLoansDifferenceFeature"] == false) {
      return const Constant(false);
    }
    return o.amount.equals(-1) & o.type.equals(ObjectiveType.loan.index);
  }

  Future<Objective?> getPersonsLongTermDifferenceLoanInstance(
      String personName) {
    return (select(objectives)
          ..where((o) =>
              (o.name.trim().lower().equals(personName.trim().toLowerCase()) |
                  o.name.equals(personName)) &
              getIsDifferenceOnlyLoanFromTable(o)))
        .getSingleOrNull();
  }

  Stream<List<Objective>> watchAllObjectives({
    String? searchFor,
    int? limit,
    int? offset,
    bool? isIncome,
    bool hideArchived = false,
    bool archivedLast = false,
    required ObjectiveType objectiveType,

    //If null - include both, if true - only difference, if false - no difference
    bool? showDifferenceLoans,
  }) {
    return (select(objectives)
          ..where((i) =>
              (hideArchived == true
                  ? i.archived.equals(false)
                  : const Constant(true)) &
              (showDifferenceLoans == null
                  ? const Constant(true)
                  : getIsDifferenceOnlyLoanFromTable(i)
                      .equals(showDifferenceLoans)) &
              i.type.equals(objectiveType.index) &
              onlyShowBasedOnIncomeObjective(i, isIncome) &
              (searchFor == null
                  ? const Constant(true)
                  : i.name
                      .collate(Collate.noCase)
                      .like("%$searchFor%")))
          ..orderBy([
            if (archivedLast) (i) => OrderingTerm.asc(i.archived),
            (i) => OrderingTerm.asc(i.order),
          ]))
        .watch();
  }

  Future<List<Objective>> getAllObjectives(
      {required ObjectiveType objectiveType,
      bool? showDifferenceLoans,
      bool? isArchived}) {
    return (select(objectives)
          ..where((t) =>
              t.type.equals(objectiveType.index) &
              (isArchived == null
                  ? const Constant(true)
                  : t.archived.equals(isArchived)) &
              (showDifferenceLoans == null
                  ? const Constant(true)
                  : getIsDifferenceOnlyLoanFromTable(objectives)
                      .equals(showDifferenceLoans)))
          ..orderBy([(c) => OrderingTerm.asc(c.order)]))
        .get();
  }

  Future<List<Objective>> getAllObjectivesWithoutType() {
    return (select(objectives)..orderBy([(c) => OrderingTerm.asc(c.order)]))
        .get();
  }

  Future<int> deleteObjective(context, Objective objective) async {
    // Clear the objective the transactions are added to
    List<Transaction> transactionsAddedToThisObjective =
        await getAllTransactionsBelongingToObjective(objective.objectivePk);
    await moveTransactionsToObjective(
        transactionsAddedToThisObjective, null, ObjectiveType.goal);
    await moveTransactionsToObjective(
        transactionsAddedToThisObjective, null, ObjectiveType.loan);

    await shiftObjectives(-1, objective.order, objectiveType: objective.type);
    await createDeleteLog(DeleteLogType.Objective, objective.objectivePk);
    return (delete(objectives)
          ..where((b) => b.objectivePk.equals(objective.objectivePk)))
        .go();
  }

  Future forceDeleteObjectives(List<String> objectivePks) async {
    return (delete(objectives)..where((t) => t.objectivePk.isIn(objectivePks)))
        .go();
  }

  Stream<double?> watchTotalAmountObjectiveLoan(
      AllWallets allWallets, Objective objective) {
    List<Stream<double?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt =
          transactions.amount.sum(filter: transactions.paid.equals(true));
      JoinedSelectStatement<$TransactionsTable, Transaction> query;

      query = selectOnly(transactions)
        ..addColumns([totalAmt])
        ..where(transactions.objectiveLoanFk.equals(objective.objectivePk) &
            transactions.walletFk.equals(wallet.walletPk) &
            transactions.income.equals(!objective.income));

      mergedStreams.add(query
          .map(((row) =>
              (row.read(totalAmt) ?? 0) *
              (amountRatioToPrimaryCurrency(allWallets, wallet.currency))))
          .watchSingle());
    }
    return totalDoubleStream(mergedStreams);
  }

  Stream<double?> watchTotalTowardsObjective(
      AllWallets allWallets, Objective objective) {
    List<Stream<double?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt =
          transactions.amount.sum(filter: transactions.paid.equals(true));
      JoinedSelectStatement<$TransactionsTable, Transaction> query;

      query = selectOnly(transactions)
        ..addColumns([totalAmt])
        ..where((objective.type == ObjectiveType.loan
                ? transactions.objectiveLoanFk.equals(objective.objectivePk)
                : transactions.objectiveFk.equals(objective.objectivePk)) &
            transactions.walletFk.equals(wallet.walletPk));

      mergedStreams.add(query
          .map(((row) =>
              (row.read(totalAmt) ?? 0) *
              (amountRatioToPrimaryCurrency(allWallets, wallet.currency))))
          .watchSingle());
    }
    return totalDoubleStream(mergedStreams);
  }

  Future<double?> getTotalTowardsObjective(AllWallets allWallets,
      String objectivePk, ObjectiveType objectiveType) async {
    double totalAmount = 0;
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt =
          transactions.amount.sum(filter: transactions.paid.equals(true));
      JoinedSelectStatement<$TransactionsTable, Transaction> query;

      query = selectOnly(transactions)
        ..addColumns([totalAmt])
        ..where(
          (objectiveType == ObjectiveType.loan
                  ? transactions.objectiveLoanFk.equals(objectivePk)
                  : transactions.objectiveLoanFk.equals(objectivePk)) &
              transactions.walletFk.equals(wallet.walletPk),
        );

      totalAmount += await query
          .map(((row) =>
              (row.read(totalAmt) ?? 0) *
              (amountRatioToPrimaryCurrency(allWallets, wallet.currency))))
          .getSingle();
    }
    return totalAmount;
  }

  Expression<bool> onlyShowBasedOnIncomeObjective(
      $ObjectivesTable tbl, bool? income) {
    return (income != null ? tbl.income.equals(income) : const Constant(true));
  }

  Expression<bool> onlyShowBasedOnObjectiveFks(
      $TransactionsTable tbl, List<String?>? objectiveFks) {
    return objectiveFks != null &&
            objectiveFks.contains(null) &&
            objectiveFks.length > 1
        ? tbl.objectiveFk
                .isIn(objectiveFks.map((value) => value ?? "0").toList()) |
            tbl.objectiveFk.isNull()
        : (objectiveFks ?? []).contains(null)
            ? tbl.objectiveFk.isNull()
            : (objectiveFks != null && objectiveFks.isNotEmpty
                ? tbl.objectiveFk
                    .isIn(objectiveFks.map((value) => value ?? "0").toList())
                : const Constant(true));
  }

  Expression<bool> onlyShowBasedOnObjectiveLoanFks(
      $TransactionsTable tbl, List<String?>? objectiveLoanFks) {
    final isNotLoanTransaction = tbl.objectiveLoanFk.isNull() &
        (tbl.type.isNull() |
            (tbl.type
                    .equalsNullable(TransactionSpecialType.credit.index)
                    .not() &
                tbl.type
                    .equalsNullable(TransactionSpecialType.debt.index)
                    .not()));

    return objectiveLoanFks != null &&
            objectiveLoanFks.contains(null) &&
            objectiveLoanFks.length > 1
        ? tbl.objectiveLoanFk
                .isIn(objectiveLoanFks.map((value) => value ?? "0").toList()) |
            isNotLoanTransaction
        : (objectiveLoanFks ?? []).contains(null)
            ? isNotLoanTransaction
            : (objectiveLoanFks != null && objectiveLoanFks.isNotEmpty
                ? tbl.objectiveLoanFk.isIn(
                    objectiveLoanFks.map((value) => value ?? "0").toList())
                : const Constant(true));
  }

  Expression<bool> onlyShowIfCertainObjective(
      $TransactionsTable tbl, String? objectivePk) {
    return (objectivePk != null
        ? tbl.objectiveFk.equals(objectivePk)
        : const Constant(true));
  }

  // Related query: watchTotalWithCountOfCreditDebt
  Stream<TotalWithCount?> watchTotalWithCountOfCreditDebtLongTermLoansOffset({
    required AllWallets allWallets,
    required bool? isCredit,
    String? searchString,
    bool followCustomPeriodCycle = false,
    String? cycleSettingsExtension = "",
    SearchFilters? searchFilters,
    DateTimeRange? forcedDateTimeRange,
    // selectedTab == 0 : one-time
    // selectedTab == 1 : long-term
    // Only apply selectedTab when searching
    required int? selectedTab,
  }) {
    List<Stream<TotalWithCount?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      // Add the total offsets of objective amounts
      Expression<double> totalAmtObjective = objectives.amount.sum();
      Expression<bool> objectiveIncome = objectives.income;
      final queryTotalObjectiveAmountOffset = selectOnly(objectives)
        ..addColumns([totalAmtObjective, objectiveIncome])
        ..where(objectives.archived.equals(false) &
            objectives.type.equals(ObjectiveType.loan.index) &
            objectives.walletFk.equals(wallet.walletPk) &
            getIsDifferenceOnlyLoanFromTable(objectives).equals(false) &
            (selectedTab == 0 && searchString != null
                ? const Constant(false)
                : const Constant(true)) &
            (selectedTab == 0 ||
                    selectedTab == null ||
                    searchString == null ||
                    searchString == ""
                ? const Constant(true)
                // Only apply this tab specific total when searching
                : (objectives.name
                    .collate(Collate.noCase)
                    .like("%${searchString ?? ""}%"))) &
            (isCredit == null
                ? const Constant(true)
                : isCredit
                    ? objectives.income.equals(true)
                    : objectives.income.equals(false)));
      mergedStreams.add(queryTotalObjectiveAmountOffset.map((row) {
        // print(row.rawData.data);
        return TotalWithCount(
            total: ((row.read(totalAmtObjective) as num?) ?? 0).abs() *
                ((row.read(objectiveIncome) ?? true) ? -1 : 1) *
                (amountRatioToPrimaryCurrency(allWallets, wallet.currency)),
            count: 0);
      }).watchSingle());
    }
    return totalTotalWithCountStream(mergedStreams);
  }

  Future<List<int?>> getTotalCountOfObjectives(
      {required ObjectiveType objectiveType}) async {
    final totalCount = objectives.objectivePk.count();
    final query = selectOnly(objectives)
      ..where(objectives.type.equals(objectiveType.index))
      ..addColumns([totalCount]);
    return query.map((row) => row.read(totalCount)).get();
  }
}
