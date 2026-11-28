part of '../tables.dart';

extension BudgetQueries on FinanceDatabase {
  // watch all labels in a category (if given)
  // Stream<List<TransactionLabel>> watchAllLabelsInCategory(int? categoryPk) {
  //   return (categoryPk != null
  //           ? (select(labels)
  //             ..where((label) => label.categoryFk.equals(categoryPk)))
  //           : select(labels))
  //       .watch();
  // }

  // // watch all labels grouped by all category
  // Stream<List<TypedResult>> watchAllLabelsGroupedByCategory() {
  //   return (select(categories).join([
  //     innerJoin(labels, labels.categoryFk.equalsExp(categories.categoryPk))
  //   ])
  //         ..groupBy([categories.categoryPk]))
  //       .watch();
  // }

  // watch all budgets that have been created
  Stream<List<Budget>> watchAllBudgets({
    String? searchFor,
    int? limit,
    int? offset,
    bool hideArchived = false,
    bool archivedLast = false,
  }) {
    return (select(budgets)
          ..where((b) =>
              (hideArchived == true
                  ? b.archived.equals(false)
                  : const Constant(true)) &
              (searchFor == null
                  ? const Constant(true)
                  : b.name
                      .collate(Collate.noCase)
                      .like("%$searchFor%")))
          ..orderBy([
            if (archivedLast) (b) => OrderingTerm.asc(b.archived),
            (b) => OrderingTerm.asc(b.order)
          ])
          ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET))
        .watch();
  }

  // watch all budgets that have been created that are pinned
  (Stream<List<Budget>>, Future<List<Budget>>) getAllPinnedBudgets(
      {int? limit, int? offset}) {
    final query = (select(budgets)
      ..where((tbl) => tbl.pinned.equals(true))
      ..orderBy([(b) => OrderingTerm.asc(b.order)])
      ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET));
    return (query.watch(), query.get());
  }

  Stream<Budget> getBudget(String budgetPk) {
    return (select(budgets)..where((b) => b.budgetPk.equals(budgetPk)))
        .watchSingle();
  }

  Future<int> getAmountOfBudgets() async {
    return (await select(budgets).get()).length;
  }

  Future moveBudget(String budgetPk, int newPosition, int oldPosition) async {
    List<Budget> budgetsList = await (select(budgets)
          ..orderBy([(b) => OrderingTerm.asc(b.order)]))
        .get();

    await batch((batch) {
      if (newPosition > oldPosition) {
        for (Budget budget in budgetsList) {
          batch.update(
            budgets,
            BudgetsCompanion(
              order: Value(budget.order - 1),
              dateTimeModified: Value(DateTime.now()),
            ),
            where: (b) =>
                b.budgetPk.equals(budget.budgetPk) &
                b.order.isBiggerOrEqualValue(oldPosition) &
                b.order.isSmallerOrEqualValue(newPosition),
          );
        }
      } else {
        for (Budget budget in budgetsList) {
          batch.update(
            budgets,
            BudgetsCompanion(
              order: Value(budget.order + 1),
              dateTimeModified: Value(DateTime.now()),
            ),
            where: (b) =>
                b.budgetPk.equals(budget.budgetPk) &
                b.order.isBiggerOrEqualValue(newPosition) &
                b.order.isSmallerOrEqualValue(oldPosition),
          );
        }
      }
      batch.update(
        budgets,
        BudgetsCompanion(
          order: Value(newPosition),
          dateTimeModified: Value(DateTime.now()),
        ),
        where: (b) => b.budgetPk.equals(budgetPk),
      );
    });
  }

  Future<bool> shiftBudgets(int direction, int pastIndexIncluding) async {
    List<Budget> budgetsList = await (select(budgets)
          ..orderBy([(b) => OrderingTerm.asc(b.order)]))
        .get();
    if (direction == -1 || direction == 1) {
      for (Budget budget in budgetsList) {
        await (update(budgets)
              ..where(
                (b) =>
                    b.order.isBiggerOrEqualValue(pastIndexIncluding) &
                    b.budgetPk.equals(budget.budgetPk),
              ))
            .write(
          BudgetsCompanion(
            order: Value(budget.order + direction),
            dateTimeModified: Value(DateTime.now()),
          ),
        );
      }
    } else {
      return false;
    }
    return true;
  }

  Future<List<CategoryBudgetLimit>> getAllNewCategoryBudgetLimits(
      DateTime lastSynced) {
    return (select(categoryBudgetLimits)
          ..where((tbl) =>
              tbl.dateTimeModified.isBiggerOrEqualValue(lastSynced) |
              tbl.dateTimeModified.isNull()))
        .get();
  }

  Future<List<Budget>> getAllNewBudgets(DateTime lastSynced) {
    return (select(budgets)
          ..where((tbl) =>
              tbl.dateTimeModified.isBiggerOrEqualValue(lastSynced) |
              tbl.dateTimeModified.isNull()))
        .get();
  }

  Future<int> createOrUpdateCategoryLimit(CategoryBudgetLimit categoryLimit,
      {bool insert = false}) async {
    double maxAmount = 999999999999;
    if (categoryLimit.amount >= maxAmount) {
      categoryLimit = categoryLimit.copyWith(amount: maxAmount);
    } else if (categoryLimit.amount <= -maxAmount)
      categoryLimit = categoryLimit.copyWith(amount: -maxAmount);

    categoryLimit =
        categoryLimit.copyWith(dateTimeModified: Value(DateTime.now()));

    CategoryBudgetLimitsCompanion companionToInsert =
        categoryLimit.toCompanion(true);

    if (insert) {
      // Use auto incremented ID when inserting
      companionToInsert =
          companionToInsert.copyWith(categoryLimitPk: const Value.absent());
    }

    return into(categoryBudgetLimits)
        .insert((companionToInsert), mode: InsertMode.insertOrReplace);
  }

  Stream<List<CategoryBudgetLimit>> watchAllCategoryLimitsInBudget(
      String budgetPk) {
    return (select(categoryBudgetLimits)
          ..where((t) => t.budgetFk.equals(budgetPk)))
        .watch();
  }

  Stream<List<CategoryWithTotal>> watchAllCategoryLimitsInBudgetWithCategory(
      String budgetPk) {
    final query = (select(categories));
    return (query.join([
      leftOuterJoin(
          categoryBudgetLimits,
          categoryBudgetLimits.categoryFk.equalsExp(categories.categoryPk) &
              categoryBudgetLimits.budgetFk.equals(budgetPk))
    ])
          ..groupBy([categories.categoryPk]))
        .map((row) {
      final TransactionCategory category = row.readTable(categories);
      CategoryBudgetLimit? categoryBudgetLimit =
          row.readTableOrNull(categoryBudgetLimits);
      return CategoryWithTotal(
        category: category,
        categoryBudgetLimit: categoryBudgetLimit,
        total: 0,
        transactionCount: -1, // This indicates that it does not have this data
      );
    }).watch();
  }

  Future<bool> toggleAbsolutePercentSpendingCategoryBudgetLimits(
    AllWallets allWallets,
    String budgetPk,
    double budgetSetAmount,
    bool absoluteToPercentage,
  ) async {
    List<CategoryBudgetLimit> limitsInserting = [];
    List<CategoryBudgetLimit> categorySpendingLimits =
        await (select(categoryBudgetLimits)
              ..where((t) => t.budgetFk.equals(budgetPk)))
            .get();
    for (CategoryBudgetLimit categorySpendingLimit in categorySpendingLimits) {
      TransactionCategory category =
          await getCategoryInstance(categorySpendingLimit.categoryFk);
      double convertedAmount;
      if (category.mainCategoryPk == null) {
        // This is a main category
        convertedAmount = categorySpendingLimit.amount;
        if (absoluteToPercentage) {
          convertedAmount = categoryBudgetLimitToPrimaryCurrency(
              allWallets, categorySpendingLimit);
          convertedAmount = convertedAmount / budgetSetAmount * 100;
        } else {
          convertedAmount = convertedAmount / 100 * budgetSetAmount;
          convertedAmount = convertedAmount *
              1 /
              amountRatioToPrimaryCurrencyGivenPk(
                  allWallets, categorySpendingLimit.walletFk);
        }
      } else {
        // This is a subcategory
        CategoryBudgetLimit? categoryLimitMain = categorySpendingLimits
            .where((e) => e.categoryFk == category.mainCategoryPk)
            .toList()
            .firstOrNull;
        double convertedAmountMain = categoryLimitMain?.amount ??
            (absoluteToPercentage ? budgetSetAmount : 100);
        convertedAmount = categorySpendingLimit.amount;
        if (absoluteToPercentage) {
          convertedAmount = categoryBudgetLimitToPrimaryCurrency(
              allWallets, categorySpendingLimit);
          convertedAmount = convertedAmount / convertedAmountMain * 100;
        } else {
          convertedAmount = (convertedAmount / 100) *
              (convertedAmountMain / 100) *
              (budgetSetAmount);
          convertedAmount = convertedAmount *
              1 /
              amountRatioToPrimaryCurrencyGivenPk(
                  allWallets, categorySpendingLimit.walletFk);
        }
      }
      limitsInserting.add(categorySpendingLimit.copyWith(
          amount: convertedAmount, dateTimeModified: Value(DateTime.now())));
      await updateBatchCategoryLimitsOnly(limitsInserting);
    }
    return true;
  }

  (Stream<CategoryBudgetLimit?>, Future<CategoryBudgetLimit?>) getCategoryLimit(
      String? budgetPk, String? categoryPk) {
    SimpleSelectStatement<$CategoryBudgetLimitsTable, CategoryBudgetLimit>
        query = (select(categoryBudgetLimits)
          ..where((t) =>
              evaluateIfNull(
                  t.budgetFk.equals(budgetPk ?? "0"), budgetPk, true) &
              evaluateIfNull(
                  t.categoryFk.equals(categoryPk ?? "0"), categoryPk, true)));
    return (query.watchSingleOrNull(), query.getSingleOrNull());
  }

  (Stream<CategoryBudgetLimit>, Future<CategoryBudgetLimit>)
      getCategoryBudgetLimitInstance(String categoryLimitPk) {
    final SimpleSelectStatement<$CategoryBudgetLimitsTable, CategoryBudgetLimit>
        query = (select(categoryBudgetLimits)
          ..where((t) => t.categoryLimitPk.equals(categoryLimitPk)));
    return (query.watchSingle(), query.getSingle());
  }

  (Stream<List<CategoryBudgetLimit>>, Future<List<CategoryBudgetLimit>>)
      getCategoryLimits() {
    final SimpleSelectStatement<$CategoryBudgetLimitsTable, CategoryBudgetLimit>
        query = (select(categoryBudgetLimits));
    return (query.watch(), query.get());
  }

  Future<bool> fixOrderBudgets() async {
    List<Budget> budgetsList = await (select(budgets)
          ..orderBy([(t) => OrderingTerm.asc(t.order)]))
        .get();
    bool requiresUpdate = false;
    for (int i = 0; i < budgetsList.length; i++) {
      if (budgetsList[i].order != i && requiresUpdate == false) {
        requiresUpdate = true;
      }
      budgetsList[i] = budgetsList[i].copyWith(
        order: i,
        // Don't update the dateTimeModified, opening the page will cause them all to have a new dateTimeModified... when something was actually not modified
        // dateTimeModified: Value(DateTime.now()),
      );
    }
    if (requiresUpdate) {
      print("Fixing order for budgets");
      await batch((batch) {
        batch.insertAll(budgets, budgetsList, mode: InsertMode.replace);
      });
    }
    return true;
  }

  Future<Budget> getBudgetFromRowId(int rowId) {
    return (select(budgets)..where((t) => t.rowId.equals(rowId))).getSingle();
  }

  // This doesn't handle order of budgets!
  Future<bool> updateBatchBudgetsOnly(List<Budget> budgetsInserting) async {
    await batch((batch) {
      batch.insertAll(budgets, budgetsInserting,
          mode: InsertMode.insertOrReplace);
    });
    return true;
  }

  Future<bool> updateBatchCategoryLimitsOnly(
      List<CategoryBudgetLimit> limitsInserting) async {
    await batch((batch) {
      batch.insertAll(categoryBudgetLimits, limitsInserting,
          mode: InsertMode.insertOrReplace);
    });
    return true;
  }

  Future<int> createOrUpdateFromSharedBudget(Budget budget,
      {insert = false}) async {
    if (budget.sharedKey != null) {
      Budget sharedBudget;

      try {
        // entry exists, update it
        List<Budget> sharedBudgets = await (select(budgets)
              ..where((t) => t.sharedKey.equals(budget.sharedKey ?? "")))
            .get();
        if (sharedBudgets.isEmpty) throw ("Need to make a new entry");
        sharedBudget = sharedBudgets.first;
        sharedBudget = budget.copyWith(
            budgetPk: sharedBudget.budgetPk,
            order: sharedBudget.order,
            pinned: sharedBudget.pinned);
        return await into(budgets).insertOnConflictUpdate(
            sharedBudget.copyWith(dateTimeModified: Value(DateTime.now())));
      } catch (e) {
        int numberOfBudgets = (await database.getAmountOfBudgets());
        // new entry is needed
        sharedBudget = budget.copyWith(
            dateTimeModified: Value(DateTime.now()), order: numberOfBudgets);
        BudgetsCompanion companionToInsert = sharedBudget.toCompanion(true);
        if (insert) {
          // Use auto incremented ID when inserting
          companionToInsert =
              companionToInsert.copyWith(budgetPk: const Value.absent());
        }
        return into(budgets).insert((companionToInsert));
      }
    } else {
      return 0;
    }
  }

  Future<Budget> getSharedBudget(String sharedKey) async {
    return (await (select(budgets)..where((t) => t.sharedKey.equals(sharedKey)))
            .get())
        .first;
  }

  // create or update a label
  // Future<int> createOrUpdateLabel(TransactionLabel label) {
  //   return into(labels).insertOnConflictUpdate(
  //       label.copyWith(dateTimeModified: Value(DateTime.now())));
  // }

  // create or update a budget

  Budget limitBudgetPeriod(Budget budget) {
    int maxTimePeriodYears = 10;
    int maxTimePeriodMonths = 100;
    int maxTimePeriodWeeks = 500;
    int maxTimePeriodDays = 1000;
    if (budget.reoccurrence == BudgetReoccurence.yearly &&
        budget.periodLength >= maxTimePeriodYears) {
      budget = budget.copyWith(periodLength: maxTimePeriodYears);
    } else if (budget.reoccurrence == BudgetReoccurence.monthly &&
        budget.periodLength >= maxTimePeriodMonths)
      budget = budget.copyWith(periodLength: maxTimePeriodMonths);
    else if (budget.reoccurrence == BudgetReoccurence.weekly &&
        budget.periodLength >= maxTimePeriodWeeks)
      budget = budget.copyWith(periodLength: maxTimePeriodWeeks);
    else if (budget.reoccurrence == BudgetReoccurence.daily &&
        budget.periodLength >= maxTimePeriodDays)
      budget = budget.copyWith(periodLength: maxTimePeriodDays);

    if (budget.periodLength <= 0) budget = budget.copyWith(periodLength: 1);

    budget = budget.copyWith(
      startDate: budget.startDate.justDay(),
    );
    return budget;
  }

  Future<int> createOrUpdateBudget(Budget budget,
      {bool updateSharedEntry = true, bool insert = false}) async {
    budget = limitBudgetPeriod(budget);

    double maxAmount = 999999999999;
    if (budget.amount >= maxAmount) budget = budget.copyWith(amount: maxAmount);

    if (updateSharedEntry == true && appStateSettings["sharedBudgets"] == false) {
      updateSharedEntry = false;
    }

    budget = budget.copyWith(name: budget.name.trim());
    // print(budget);

    if (budget.sharedKey != null && updateSharedEntry == true) {
      FirebaseFirestore? db = await firebaseGetDBInstance();
      if (db == null) {
        return -1;
      }
      DocumentReference collectionRef =
          db.collection('budgets').doc(budget.sharedKey);
      collectionRef.update({
        "name": budget.name,
        "amount": budget.amount,
        "colour": budget.colour,
        "startDate": budget.startDate,
        "endDate": budget.endDate,
        "periodLength": budget.periodLength,
        "reoccurrence": enumRecurrence[budget.reoccurrence],
      });
    }

    budget = budget.copyWith(dateTimeModified: Value(DateTime.now()));
    BudgetsCompanion companionToInsert = budget.toCompanion(true);

    if (insert) {
      // Use auto incremented ID when inserting
      companionToInsert = companionToInsert.copyWith(budgetPk: const Value.absent());

      // If homepage section disabled and user added a budget, enable homepage section
      // if (appStateSettings["showPinnedBudgets"] == false &&
      //     budget.pinned == true) {
      //   int amountBudgets = (await getAllBudgets()).length;
      //   if (amountBudgets <= 0) {
      //     await updateSettings("showPinnedBudgets", true,
      //         updateGlobalState: false, pagesNeedingRefresh: [0]);
      //     await updateSettings("showPinnedBudgetsFullScreen", true,
      //         updateGlobalState: false, pagesNeedingRefresh: [0]);
      //   }
      // }
    }

    return into(budgets)
        .insert((companionToInsert), mode: InsertMode.insertOrReplace);
  }

  // get budget given key
  Future<Budget> getBudgetInstance(String budgetPk) async {
    final budget = await (select(budgets)..where((t) => t.budgetPk.equals(budgetPk)))
        .getSingleOrNull();
    if (budget != null) return budget;
    final first = await (select(budgets)..limit(1)).getSingleOrNull();
    if (first != null) return first;
    return Budget(
      budgetPk: budgetPk,
      name: "Default",
      colour: null,
      dateCreated: DateTime.now(),
      dateTimeModified: null,
      amount: 0,
      order: 0,
      walletFk: "0",
      walletFks: [],
      categoryFks: [],
      categoryFksExclude: [],
      startDate: DateTime.now(),
      endDate: DateTime.now(),
      periodLength: 1,
      reoccurrence: BudgetReoccurence.monthly,
      budgetTransactionFilters: [],
      memberTransactionFilters: [],
      sharedKey: null,
      sharedOwnerMember: null,
      sharedDateUpdated: null,
      sharedMembers: [],
      sharedAllMembersEver: [],
      income: false,
      pinned: false,
      archived: false,
      addedTransactionsOnly: false,
      isAbsoluteSpendingLimit: false,
    );
  }

  Future<List<Budget>> getAllBudgets({bool? sharedBudgetsOnly}) {
    return (select(budgets)
          ..where((b) => ((sharedBudgetsOnly == null
              ? const Constant(true)
              : sharedBudgetsOnly == true
                  ? b.sharedKey.isNotNull()
                  : b.sharedKey.isNull())))
          ..orderBy([(c) => OrderingTerm.asc(c.order)]))
        .get();
  }

  Future<List<CategoryBudgetLimit>> getAllCategorySpendingLimits() {
    return (select(categoryBudgetLimits)).get();
  }

  Future<List<CategoryBudgetLimit>> getAllCategorySpendingLimitsInBudget(
      String budgetPk) {
    return (select(categoryBudgetLimits)
          ..where((l) => l.budgetFk.equals(budgetPk)))
        .get();
  }

  Stream<List<Budget>> watchAllAddableBudgets({bool archivedLast = true}) {
    return (select(budgets)
          ..where((b) => (b.sharedKey.isNotNull() |
              (b.addedTransactionsOnly.equals(true) & b.sharedKey.isNull())))
          ..orderBy([
            if (archivedLast) (b) => OrderingTerm.asc(b.archived),
            (b) => OrderingTerm.asc(b.order)
          ]))
        .watch();
  }

  Stream<List<Budget>> watchAllNonAddableBudgets() {
    return (select(budgets)
          ..where((b) => (b.addedTransactionsOnly.equals(false)))
          ..orderBy([(c) => OrderingTerm.asc(c.order)]))
        .watch();
  }

  Future<List<String>> getAllMembersOfBudgets() async {
    List<Budget> sharedBudgets = await getAllBudgets(sharedBudgetsOnly: true);
    Set<String> members = {};
    for (Budget budget in sharedBudgets) {
      for (String member in budget.sharedAllMembersEver ?? []) {
        members.add(member);
      }
    }
    return members.toList();
  }

  // delete budget given key
  Future<int> deleteBudget(context, Budget budget) async {
    if (budget.sharedKey != null) {
      loadingIndeterminateKey.currentState?.setVisibility(true);
      if (budget.sharedOwnerMember == SharedOwnerMember.owner) {
        bool result = await removedSharedFromBudget(budget);
      } else {
        bool result = await leaveSharedBudget(budget);
      }
      loadingIndeterminateKey.currentState?.setVisibility(false);
    }
    if (budget.addedTransactionsOnly) {
      // Clear the budget the transactions are added to
      List<Transaction> transactionsAddedToThisBudget =
          await getAllTransactionsBelongingToSharedBudget(budget.budgetPk);
      await moveTransactionsToBudget(transactionsAddedToThisBudget, null);
    }

    List<Transaction> transactionsExcludedFromThisBudget =
        await getAllTransactionsBelongingToExcludedBudget(budget.budgetPk);
    await clearExcludeTransactions(
        transactionsExcludedFromThisBudget, budget.budgetPk);

    if (appStateSettings["lineGraphDisplayType"] ==
            LineGraphDisplay.Budget.index &&
        appStateSettings["lineGraphReferenceBudgetPk"] == budget.budgetPk) {
      updateSettings(
        "lineGraphDisplayType",
        LineGraphDisplay.Default30Days.index,
        pagesNeedingRefresh: [0],
        updateGlobalState: false,
      );
    }

    await shiftBudgets(-1, budget.order);
    await deleteCategoryBudgetLimitsInBudget(budget.budgetPk);
    await createDeleteLog(DeleteLogType.Budget, budget.budgetPk);
    return (delete(budgets)..where((b) => b.budgetPk.equals(budget.budgetPk)))
        .go();
  }

  Future forceDeleteBudgets(List<String> budgetPks) async {
    return (delete(budgets)..where((t) => t.budgetPk.isIn(budgetPks))).go();
  }

  Future deleteCategoryBudgetLimit(String categoryLimitPk) async {
    await createDeleteLog(DeleteLogType.CategoryBudgetLimit, categoryLimitPk);
    return (delete(categoryBudgetLimits)
          ..where((t) => t.categoryLimitPk.equals(categoryLimitPk)))
        .go();
  }

  Future deleteCategoryBudgetLimitsInBudget(String budgetPk) async {
    List<CategoryBudgetLimit> limitsToDelete =
        await (select(categoryBudgetLimits)
              ..where((t) => t.budgetFk.equals(budgetPk)))
            .get();
    List<String> limitPks =
        limitsToDelete.map((limit) => limit.categoryLimitPk).toList();
    await createDeleteLogs(DeleteLogType.TransactionAssociatedTitle, limitPks);
    return (delete(categoryBudgetLimits)
          ..where((t) => t.budgetFk.equals(budgetPk)))
        .go();
  }

  Future deleteCategoryBudgetLimitsInCategory(String categoryPk) async {
    List<CategoryBudgetLimit> limitsToDelete =
        await (select(categoryBudgetLimits)
              ..where((t) => t.categoryFk.equals(categoryPk)))
            .get();
    List<String> limitPks =
        limitsToDelete.map((limit) => limit.categoryLimitPk).toList();
    await createDeleteLogs(DeleteLogType.TransactionAssociatedTitle, limitPks);
    return (delete(categoryBudgetLimits)
          ..where((t) => t.categoryFk.equals(categoryPk)))
        .go();
  }

  // If a category budget limit is not tied to an existing wallet,
  // make it the primary currency
  // This is because the total banner category limits would be incorrect
  // (Would not default to a factor of one since we loop through the wallets,
  // not the wallets that the limits exist in)
  //
  // Also delete any spending category limit that is not tied to any category
  Future<bool> fixWanderingCategoryLimitsInBudget({
    required AllWallets allWallets,
  }) async {
    List<CategoryBudgetLimit> wanderingLimits =
        await (select(categoryBudgetLimits)
              ..where((t) => t.walletFk.isNotIn(allWallets.indexedByPk.keys)))
            .get();
    for (CategoryBudgetLimit limit in wanderingLimits) {
      await createOrUpdateCategoryLimit(
          limit.copyWith(walletFk: appStateSettings["selectedWalletPk"]));
    }

    //Remove limits not belonging to a category
    List<TransactionCategory> allCategories = await select(categories).get();
    List<String> categoryKeys = allCategories.map((e) => e.categoryPk).toList();
    List<CategoryBudgetLimit> wanderingCategoryLimits =
        await (select(categoryBudgetLimits)
              ..where((t) => t.categoryFk.isNotIn(categoryKeys)))
            .get();
    for (CategoryBudgetLimit limit in wanderingCategoryLimits) {
      await deleteCategoryBudgetLimit(limit.categoryLimitPk);
    }
    if (wanderingCategoryLimits.isNotEmpty) {
      print("Deleted wandering spending limits with no category");
    }

    //Remove limits not belonging to a budget
    List<Budget> allBudgets = await select(budgets).get();
    List<String> budgetKeys = allBudgets.map((e) => e.budgetPk).toList();
    List<CategoryBudgetLimit> wanderingBudgetLimits =
        await (select(categoryBudgetLimits)
              ..where((t) => t.budgetFk.isNotIn(budgetKeys)))
            .get();
    for (CategoryBudgetLimit limit in wanderingBudgetLimits) {
      await deleteCategoryBudgetLimit(limit.categoryLimitPk);
    }
    if (wanderingBudgetLimits.isNotEmpty) {
      print("Deleted wandering spending limits with no budget");
    }

    List<String> duplicatedCategoryLimits = await customSelect(
      '''
        SELECT * FROM category_budget_limits
        WHERE category_limit_pk NOT IN (
          SELECT MAX(category_limit_pk) FROM category_budget_limits
          GROUP BY budget_fk, category_fk
        )
      ''',
      readsFrom: {categoryBudgetLimits},
    ).map((row) => row.read<String>('category_limit_pk')).get();
    for (String limitPkDuplicate in duplicatedCategoryLimits) {
      await deleteCategoryBudgetLimit(limitPkDuplicate);
    }
    if (duplicatedCategoryLimits.isNotEmpty) {
      print(
          "Deleted wandering spending limits that duplicate a budget AND category id");
    }

    return true;
  }

  Stream<double?> watchTotalOfCategoryLimitsInBudgetWithCategories({
    required AllWallets allWallets,
    required String budgetPk,
    required List<String>? categoryPks,
    required List<String>? categoryPksExclude,
    required bool isAbsoluteSpendingLimit,
  }) {
    if (isAbsoluteSpendingLimit == false) {
      final totalAmt = categoryBudgetLimits.amount.sum();
      JoinedSelectStatement<$CategoryBudgetLimitsTable, CategoryBudgetLimit>
          query;

      query = selectOnly(categoryBudgetLimits)
        ..join([
          leftOuterJoin(categories,
              categories.categoryPk.equalsExp(categoryBudgetLimits.categoryFk))
        ])
        ..addColumns([totalAmt])
        ..where(categories.mainCategoryPk.isNull() &
            categoryBudgetLimits.budgetFk.equals(budgetPk) &
            isInCategory(
                categoryBudgetLimits, categoryPks, categoryPksExclude));

      return query.map((row) => row.read(totalAmt)).watchSingleOrNull();
    } else {
      List<Stream<double?>> mergedStreams = [];
      for (TransactionWallet wallet in allWallets.list) {
        final totalAmt = categoryBudgetLimits.amount.sum();
        JoinedSelectStatement<$CategoryBudgetLimitsTable, CategoryBudgetLimit>
            query;

        query = selectOnly(categoryBudgetLimits)
          ..join([
            leftOuterJoin(
                categories,
                categories.categoryPk
                    .equalsExp(categoryBudgetLimits.categoryFk))
          ])
          ..addColumns([totalAmt])
          ..where(categoryBudgetLimits.walletFk.equals(wallet.walletPk) &
              categories.mainCategoryPk.isNull() &
              categoryBudgetLimits.budgetFk.equals(budgetPk) &
              isInCategory(
                  categoryBudgetLimits, categoryPks, categoryPksExclude));

        mergedStreams.add(query
            .map(((row) =>
                (row.read(totalAmt) ?? 0) *
                (amountRatioToPrimaryCurrency(allWallets, wallet.currency))))
            .watchSingle());
      }

      return totalDoubleStream(mergedStreams);
    }
  }

  Stream<double?> watchTotalOfCategoryLimitsInBudgetWithSubCategories(
      {required AllWallets allWallets,
      required String mainCategoryPk,
      required String budgetPk,
      required List<String>? categoryPks,
      required List<String>? categoryPksExclude,
      required bool isAbsoluteSpendingLimit}) {
    if (isAbsoluteSpendingLimit == false) {
      final totalAmt = categoryBudgetLimits.amount.sum();
      JoinedSelectStatement<$CategoryBudgetLimitsTable, CategoryBudgetLimit>
          query;

      query = selectOnly(categoryBudgetLimits)
        ..join([
          leftOuterJoin(categories,
              categories.categoryPk.equalsExp(categoryBudgetLimits.categoryFk))
        ])
        ..addColumns([totalAmt])
        ..where(categories.mainCategoryPk.equals(mainCategoryPk) &
            categoryBudgetLimits.budgetFk.equals(budgetPk) &
            isInCategory(
                categoryBudgetLimits, categoryPks, categoryPksExclude));

      return query.map((row) => row.read(totalAmt)).watchSingleOrNull();
    } else {
      List<Stream<double?>> mergedStreams = [];
      for (TransactionWallet wallet in allWallets.list) {
        final totalAmt = categoryBudgetLimits.amount.sum();
        JoinedSelectStatement<$CategoryBudgetLimitsTable, CategoryBudgetLimit>
            query;

        query = selectOnly(categoryBudgetLimits)
          ..join([
            leftOuterJoin(
                categories,
                categories.categoryPk
                    .equalsExp(categoryBudgetLimits.categoryFk))
          ])
          ..addColumns([totalAmt])
          ..where(categoryBudgetLimits.walletFk.equals(wallet.walletPk) &
              categories.mainCategoryPk.equals(mainCategoryPk) &
              categoryBudgetLimits.budgetFk.equals(budgetPk) &
              isInCategory(
                  categoryBudgetLimits, categoryPks, categoryPksExclude));

        mergedStreams.add(query
            .map(((row) =>
                (row.read(totalAmt) ?? 0) *
                (amountRatioToPrimaryCurrency(allWallets, wallet.currency))))
            .watchSingle());
      }
      return totalDoubleStream(mergedStreams);
    }
  }

  Expression<bool> onlyShowBasedOnBudgetFks(
      $TransactionsTable tbl, List<String?>? budgetFks) {
    return budgetFks != null && budgetFks.contains(null) && budgetFks.length > 1
        ? tbl.sharedReferenceBudgetPk
                .isIn(budgetFks.map((value) => value ?? "0").toList()) |
            tbl.sharedReferenceBudgetPk.isNull()
        : (budgetFks ?? []).contains(null)
            ? tbl.sharedReferenceBudgetPk.isNull()
            : (budgetFks != null && budgetFks.isNotEmpty
                ? tbl.sharedReferenceBudgetPk
                    .isIn(budgetFks.map((value) => value ?? "0").toList())
                : const Constant(true));
  }

  Expression<bool> onlyShowBasedOnExcludedBudgetFks(
      $TransactionsTable tbl, List<String>? excludedBudgetFks) {
    Expression<bool> result = const Constant(true);
    for (String excludedBudgetFk in excludedBudgetFks ?? []) {
      result = result & tbl.budgetFksExclude.contains(excludedBudgetFk);
    }
    return result;
  }

  Expression<bool> onlyShowIfCertainBudget(
      $TransactionsTable tbl, String? budgetPk) {
    return (budgetPk != null
        ? tbl.sharedReferenceBudgetPk.equals(budgetPk)
        : const Constant(true));
  }

  Expression<bool> onlyShowIfNotExcludedFromBudget(
      $TransactionsTable tbl, String? budgetPk) {
    return (budgetPk != null
        ? tbl.budgetFksExclude.isNull() |
            (tbl.budgetFksExclude.isNotNull() &
                tbl.budgetFksExclude.contains(budgetPk).not())
        : const Constant(true));
  }

  Stream<double?> watchTotalOfBudget({
    required AllWallets allWallets,
    required DateTime start,
    required DateTime end,
    required List<String>? categoryFks,
    required List<String>? categoryFksExclude,
    required List<BudgetTransactionFilters>? budgetTransactionFilters,
    required List<String>? memberTransactionFilters,
    String? member,
    String? onlyShowTransactionsBelongingToBudgetPk,
    Budget? budget,
    bool allTime = false,
    List<String>? walletPks,
    bool? isIncome,
    bool followCustomPeriodCycle = false,
    String? mainCategoryPkIfSubCategories,
    String cycleSettingsExtension = "",
    SearchFilters? searchFilters,
    DateTimeRange? forcedDateTimeRange,
    bool paidOnly = true,
  }) {
    DateTime startDate = start.justDay();
    DateTime endDate = end.justDay();
    // we have to convert currencies to account for all wallets
    List<Stream<double?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      if (walletPks != null && walletPks.contains(wallet.walletPk) == false) {
        continue;
      }
      final totalAmt = transactions.amount.sum(
          filter: paidOnly == true
              ? transactions.paid.equals(true)
              : const Constant(true));
      final query = selectOnly(transactions)
        ..addColumns([totalAmt])
        // This query should match that of the one below!
        // watchTotalSpentInEachCategoryInTimeRangeFromCategories
        // If you make changes to this, make changes here: watchTotalSpentInEachCategoryInTimeRangeFromCategories
        ..where(onlyShowIfFollowsSearchFilters(
              transactions,
              searchFilters,
              joinedWithSubcategoriesTable: null,
              joinedWithCategories: false,
              joinedWithBudgets: false,
              joinedWithObjectives: false,
              joinedWithObjectiveLoans: null,
            ) &
            onlyShowBasedOnTimeRange(transactions, startDate, endDate, budget,
                allTime: allTime) &
            isInCategory(transactions, categoryFks, categoryFksExclude) &
            onlyShowBasedOnWalletFks(transactions, budget?.walletFks) &
            onlyShowIfNotBalanceCorrection(transactions, isIncome) &
            onlyShowIfFollowCustomPeriodCycle(
              transactions,
              followCustomPeriodCycle,
              cycleSettingsExtension: cycleSettingsExtension,
              forcedDateTimeRange: forcedDateTimeRange,
            ) &
            // evaluateIfNull(tbl.income.equals(income ?? false), income, true) &
            transactions.walletFk.equals(wallet.walletPk) &
            onlyShowIfFollowsFilters(transactions,
                budget: budget,
                budgetTransactionFilters: budgetTransactionFilters,
                memberTransactionFilters: memberTransactionFilters) &
            onlyShowIfMember(transactions, member) &
            onlyShowBasedOnIncome(transactions, isIncome) &
            onlyShowIfNotExcludedFromBudget(transactions, budget?.budgetPk) &
            onlyShowIfCertainBudget(
                transactions, onlyShowTransactionsBelongingToBudgetPk) &
            (mainCategoryPkIfSubCategories == null
                ? const Constant(true)
                : transactions.categoryFk
                    .equals(mainCategoryPkIfSubCategories)));
      mergedStreams.add(query
          .map((row) =>
              (row.read(totalAmt) ?? 0) *
              (amountRatioToPrimaryCurrency(allWallets, wallet.currency)))
          .watchSingle());
    }
    return totalDoubleStream(mergedStreams);
  }
}
