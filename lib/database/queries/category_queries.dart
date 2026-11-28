part of '../tables.dart';

extension CategoryQueries on FinanceDatabase {
  Future<Map<String, TransactionCategory>> getAllCategoriesIndexed() async {
    List<TransactionCategory> allCategories = (await ((select(categories)
          ..orderBy([(w) => OrderingTerm.asc(w.order)]))
        .get()));
    Map<String, TransactionCategory> indexedByPk = {
      for (TransactionCategory category in allCategories)
        category.categoryPk: category,
    };
    return indexedByPk;
  }

  Future<List<TransactionCategory>> getAllNewCategories(DateTime lastSynced) {
    return (select(categories)
          ..where((tbl) =>
              tbl.dateTimeModified.isBiggerOrEqualValue(lastSynced) |
              tbl.dateTimeModified.isNull()))
        .get();
  }

  Future<TransactionCategory?> getRelatingCategory(String searchFor,
      {bool onlySubCategories = false,
      String? mainCategoryPkMustBe}) async {
    Future<TransactionCategory?> getCategory(
            Expression<bool> nameMatching) async =>
        (await (select(categories)
                  ..where((c) =>
                      (onlySubCategories
                          ? onlyShowMainCategoryListing(c).not()
                          : onlyShowMainCategoryListing(c)) &
                      evaluateIfNull(
                          c.mainCategoryPk.equals(mainCategoryPkMustBe ?? ""),
                          mainCategoryPkMustBe,
                          true) &
                      nameMatching)
                  ..orderBy([(c) => OrderingTerm.desc(c.order)])
                  ..limit(1))
                .get())
            .firstOrNull;

    TransactionCategory? category;
    category = await getCategory(categories.name.equals(searchFor));
    category ??= await getCategory(categories.name
          .lower()
          .trim()
          .equals(searchFor.toLowerCase().trim()));
    category ??= await getCategory(
          categories.name.collate(Collate.noCase).like("%$searchFor%"));
    return category;
  }

  Stream<TransactionCategory> watchCategory(String categoryPk) {
    return (select(categories)..where((t) => t.categoryPk.equals(categoryPk)))
        .watchSingleOrNull()
        .map((category) =>
            category ??
            TransactionCategory(
              categoryPk: categoryPk,
              name: "Default",
              colour: null,
              iconName: null,
              emojiIconName: null,
              order: 0,
              income: false,
              dateCreated: DateTime.now(),
              dateTimeModified: null,
              archived: false,
            ));
  }

  Stream<TransactionCategory?> watchBalanceCorrectionCategory() {
    return (select(categories)..where((t) => t.categoryPk.equals("0")))
        .watchSingleOrNull();
  }

  (Stream<TransactionCategory>, Future<TransactionCategory>) getCategory(
      String categoryPk) {
    final SimpleSelectStatement<$CategoriesTable, TransactionCategory> query =
        (select(categories)..where((c) => c.categoryPk.equals(categoryPk)));
    final stream = query.watchSingleOrNull().map((c) =>
        c ??
        TransactionCategory(
          categoryPk: categoryPk,
          name: "Default",
          colour: null,
          iconName: null,
          emojiIconName: null,
          order: 0,
          income: false,
          dateCreated: DateTime.now(),
          dateTimeModified: null,
          archived: false,
        ));
    final future = query.getSingleOrNull().then((c) =>
        c ??
        TransactionCategory(
          categoryPk: categoryPk,
          name: "Default",
          colour: null,
          iconName: null,
          emojiIconName: null,
          order: 0,
          income: false,
          dateCreated: DateTime.now(),
          dateTimeModified: null,
          archived: false,
        ));
    return (stream, future);
  }

  Future<bool> fixOrderCategories(
      {String? mainCategoryPkIfSubCategoryOrderFixing}) async {
    List<TransactionCategory> categoriesList = await (select(categories)
          ..where((c) => mainCategoryPkIfSubCategoryOrderFixing == null
              ? onlyShowMainCategoryListing(c)
              : c.mainCategoryPk.equals(mainCategoryPkIfSubCategoryOrderFixing))
          ..orderBy([(t) => OrderingTerm.asc(t.order)]))
        .get();
    bool requiresUpdate = false;
    for (int i = 0; i < categoriesList.length; i++) {
      if (categoriesList[i].order != i && requiresUpdate == false) {
        requiresUpdate = true;
      }
      categoriesList[i] = categoriesList[i].copyWith(
        order: i,
        // Don't update the dateTimeModified, opening the page will cause them all to have a new dateTimeModified... when something was actually not modified
        // dateTimeModified: Value(DateTime.now()),
      );
    }
    if (requiresUpdate) {
      print("Fixing order for categories");
      await batch((batch) {
        batch.insertAll(categories, categoriesList, mode: InsertMode.replace);
      });
    }
    return true;
  }

  Future<TransactionCategory> getCategoryFromRowId(int rowId) {
    return (select(categories)..where((c) => c.rowId.equals(rowId)))
        .getSingle();
  }

  Future<bool> updateBatchCategoriesOnly(
      List<TransactionCategory> categoriesInserting) async {
    await batch((batch) {
      batch.insertAll(categories, categoriesInserting,
          mode: InsertMode.insertOrReplace);
    });
    return true;
  }

  // Future<int> deleteBatchWalletsGivenPks(List<int> walletPks) async {
  //   return (delete(wallets)..where((tbl) => tbl.walletPk.isIn(walletPks))).go();
  // }

  // Future<bool> deleteBatchWallets(
  //     List<TransactionWallet> walletsDeleting) async {
  //   await batch((batch) {
  //     for (TransactionWallet wallet in walletsDeleting)
  //       batch.delete(wallets, wallet);
  //   });
  //   return true;
  // }

  // Future<int> deleteBatchCategoriesGivenPks(List<int> categoryPks) async {
  //   return (delete(categories)
  //         ..where((tbl) => tbl.categoryPk.isIn(categoryPks)))
  //       .go();
  // }

  // Future<bool> deleteBatchCategories(
  //     List<TransactionCategory> categoriesDeleting) async {
  //   await batch((batch) {
  //     for (TransactionCategory category in categoriesDeleting)
  //       batch.delete(categories, category);
  //   });
  //   return true;
  // }

  // Future<int> deleteBatchBudgetsGivenPks(List<int> budgetPks) async {
  //   return (delete(budgets)..where((tbl) => tbl.budgetPk.isIn(budgetPks))).go();
  // }

  // // This doesn't handle shared budgets!
  // Future<bool> deleteBatchBudgets(List<Budget> budgetsDeleting) async {
  //   await batch((batch) {
  //     for (Budget budget in budgetsDeleting) batch.delete(budgets, budget);
  //   });
  //   return true;
  // }

  // Future<int> deleteBatchCategoryBudgetLimitsGivenPks(
  //     List<int> categoryLimitPks) async {
  //   return (delete(categoryBudgetLimits)
  //         ..where((tbl) => tbl.categoryLimitPk.isIn(categoryLimitPks)))
  //       .go();
  // }

  // Future<bool> deleteBatchCategoryBudgetLimit(
  //     List<CategoryBudgetLimit> categoryBudgetLimitDeleting) async {
  //   await batch((batch) {
  //     for (CategoryBudgetLimit categoryBudgetLimit
  //         in categoryBudgetLimitDeleting)
  //       batch.delete(categoryBudgetLimits, categoryBudgetLimit);
  //   });
  //   return true;
  // }

  // Future<int> deleteBatchAssociatedTitlesGivenTransactionPks(
  //     List<int> associatedTitlePks) async {
  //   return (delete(associatedTitles)
  //         ..where((tbl) => tbl.associatedTitlePk.isIn(associatedTitlePks)))
  //       .go();
  // }

  // // This doesn't handle order of titles!
  // Future<bool> deleteBatchAssociatedTitles(
  //     List<TransactionAssociatedTitle> associatedTitlesDeleting) async {
  //   await batch((batch) {
  //     for (TransactionAssociatedTitle associatedTitle
  //         in associatedTitlesDeleting)
  //       batch.delete(associatedTitles, associatedTitle);
  //   });
  //   return true;
  // }

  // Future<int> deleteBatchTransactionsGivenPks(List<int> transactionPks) async {
  //   return (delete(transactions)
  //         ..where((tbl) => tbl.transactionPk.isIn(transactionPks)))
  //       .go();
  // }

  // // This doesn't handle shared transactions!
  // // updateShared is always false
  // Future<bool> deleteBatchTransactions(
  //     List<Transaction> transactionsDeleting) async {
  //   await batch((batch) {
  //     for (Transaction transaction in transactionsDeleting)
  //       batch.delete(transactions, transaction);
  //   });
  //   return true;
  // }

  // Future<int> deleteBatchScannerTemplatesGivenPks(
  //     List<int> scannerTemplatePks) async {
  //   return (delete(scannerTemplates)
  //         ..where((tbl) => tbl.scannerTemplatePk.isIn(scannerTemplatePks)))
  //       .go();
  // }

  // Future<bool> deleteBatchScannerTemplates(
  //     List<ScannerTemplate> scannerTemplatesDeleting) async {
  //   await batch((batch) {
  //     for (ScannerTemplate scannerTemplate in scannerTemplatesDeleting)
  //       batch.delete(scannerTemplates, scannerTemplate);
  //   });
  //   return true;
  // }

  // ************************************************************
  // ************************************************************

  // create or update a category
  Future<int> createOrUpdateCategory(
    TransactionCategory category, {
    bool updateSharedEntry = true,
    DateTime? customDateTimeModified,
    bool insert = false,
  }) async {
    if (updateSharedEntry == true && appStateSettings["sharedBudgets"] == false) {
      updateSharedEntry = false;
    }

    category = category.copyWith(name: category.name.trim());
    category = category.copyWith(
        dateTimeModified: Value(customDateTimeModified ?? DateTime.now()));
    CategoriesCompanion companionToInsert = category.toCompanion(true);

    if (insert) {
      // Use auto incremented ID when inserting
      companionToInsert =
          companionToInsert.copyWith(categoryPk: const Value.absent());
    }

    // We need to ensure the value is set back to null, so insert/replace
    int result = await into(categories)
        .insert((companionToInsert), mode: InsertMode.insertOrReplace);

    if (updateSharedEntry) {
      updateTransactionOnServerAfterChangingCategoryInformation(category);
    }
    return result;
  }

  // get category given key
  Future<TransactionCategory> getCategoryInstance(String categoryPk) async {
    final category = await getCategoryInstanceOrNull(categoryPk);
    if (category != null) return category;
    final firstCategory =
        await (select(categories)..limit(1)).getSingleOrNull();
    if (firstCategory != null) return firstCategory;
    return TransactionCategory(
      categoryPk: categoryPk,
      name: "Default",
      colour: null,
      iconName: null,
      emojiIconName: null,
      order: 0,
      income: false,
      dateCreated: DateTime.now(),
      dateTimeModified: null,
      archived: false,
    );
  }

  Future<TransactionCategory?> getCategoryInstanceOrNull(String categoryPk) {
    return (select(categories)..where((c) => c.categoryPk.equals(categoryPk)))
        .getSingleOrNull();
  }

  // get category given name
  // Returns either subcategory or category!
  Future<TransactionCategory> getCategoryInstanceGivenName(String name) async {
    return (await (select(categories)..where((c) => c.name.equals(name))).get())
        .first;
  }

  // Returns either subcategory or category!
  Future<TransactionCategory> getCategoryInstanceGivenNameTrim(
      String name) async {
    return (await (select(categories)
              ..where((c) =>
                  c.name.lower().trim().equals(name.toLowerCase().trim())))
            .get())
        .first;
  }

  Stream<List<TransactionCategory>> watchAllCategories({
    String? searchFor,
    int? limit,
    int? offset,
    List<String>? mainCategoryPks,
    bool? selectedIncome,
  }) {
    return (select(categories)
          ..where((c) => ((mainCategoryPks == null
                  ? onlyShowMainCategoryListing(c)
                  : c.mainCategoryPk.isIn(mainCategoryPks)) &
              (selectedIncome == true
                  ? c.income.equals(true) & c.categoryPk.equals("0").not()
                  : selectedIncome == false
                      ? c.income.equals(false) & c.categoryPk.equals("0").not()
                      : const Constant(true)) &
              (searchFor == null
                  ? const Constant(true)
                  : c.name
                      .collate(Collate.noCase)
                      .like("%$searchFor%"))))
          ..orderBy([
            (c) => OrderingTerm.asc(c.mainCategoryPk),
            (c) => OrderingTerm.asc(c.order),
          ])
          ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET))
        .watch();
  }

  Stream<List<CategoryWithDetails>> watchAllMainCategoriesWithDetails({
    String? searchFor,
  }) {
    JoinedSelectStatement<HasResultSet, dynamic> query;
    final totalCount = transactions.transactionPk.count();
    query = (select(categories)
          ..where((c) => (onlyShowMainCategoryListing(c) &
              (searchFor == null
                  ? const Constant(true)
                  : c.name
                      .collate(Collate.noCase)
                      .like("%$searchFor%"))))
          ..orderBy([
            (c) => OrderingTerm.asc(c.order),
          ]))
        .join([
      leftOuterJoin(transactions,
          transactions.categoryFk.equalsExp(categories.categoryPk)),
    ])
      ..groupBy([categories.categoryPk])
      ..addColumns([totalCount]);

    return query.watch().map((rows) => rows.map((row) {
          return CategoryWithDetails(
            category: row.readTable(categories),
            numberTransactions: row.read(totalCount),
          );
        }).toList());
  }

  Stream<Map<String, TransactionCategory>> watchAllCategoriesIndexed() {
    return (select(categories)..orderBy([(w) => OrderingTerm.asc(w.order)]))
        .watch()
        .map((categories) {
      Map<String, TransactionCategory> indexedByPk = {
        for (TransactionCategory category in categories)
          category.categoryPk: category,
      };
      return indexedByPk;
    });
  }

  Stream<Map<String, List<TransactionCategory>>>
      watchAllSubCategoriesIndexedByMainCategoryPk() {
    return (select(categories)..orderBy([(w) => OrderingTerm.asc(w.order)]))
        .watch()
        .map((categories) {
      Map<String, List<TransactionCategory>> indexedByPk = {
        for (TransactionCategory category in categories)
          category.categoryPk: categories
              .where((c) => c.mainCategoryPk == category.categoryPk)
              .toList(),
      };
      return indexedByPk;
    });
  }

  // Stream<Map<String, ListSubCategoriesWithMainCategory>>
  //     watchAllSubCategoriesIndexedByMainCategoryPk() {
  //   final totalCount = transactions.transactionPk.count();

  //   return ((select(categories)..orderBy([(w) => OrderingTerm.asc(w.order)]))
  //           .join([
  //     leftOuterJoin(transactions,
  //         transactions.categoryFk.equalsExp(categories.categoryPk)),
  //   ])
  //         ..groupBy([categories.categoryPk])
  //         ..addColumns([totalCount]))
  //       .watch()
  //       .map((rows) {
  //     Map<String, ListSubCategoriesWithMainCategory> indexedByPk = {};
  //     for (TypedResult row in rows) {
  //       TransactionCategory category = row.readTable(categories);
  //       indexedByPk[category.categoryPk] = ListSubCategoriesWithMainCategory(
  //           mainCategory: CategoryWithDetails(
  //               category: category, numberTransactions: row.read(totalCount)),
  //           subcategories: rows
  //               .where((TypedResult row) =>
  //                   row.readTable(categories).mainCategoryPk ==
  //                   category.categoryPk)
  //               .map((row) => row.readTable(categories))
  //               .toList());
  //     }
  //     return indexedByPk;
  //   });
  // }

  Stream<List<TransactionCategory>> watchAllSubCategoriesOfMainCategory(
      String mainCategoryPk) {
    return (select(categories)
          ..where((c) => (c.mainCategoryPk.equals(mainCategoryPk)))
          ..orderBy([(c) => OrderingTerm.asc(c.order)]))
        .watch();
  }

  Future<List<TransactionCategory>> getAllSubCategoriesOfMainCategory(
      String mainCategoryPk) {
    return (select(categories)
          ..where((c) => (c.mainCategoryPk.equals(mainCategoryPk)))
          ..orderBy([(c) => OrderingTerm.asc(c.order)]))
        .get();
  }

  Stream<Map<String, TransactionCategory>> watchAllCategoriesMapped(
      {int? limit, int? offset}) {
    return (select(categories)
          ..where((c) => onlyShowMainCategoryListing(c))
          ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET))
        .watch()
        .map((categoryList) => {
              for (TransactionCategory category in categoryList)
                category.categoryPk: category
            });
  }

  Future<List<TransactionCategory>> getAllCategories(
      {int? limit,
      int? offset,
      List<String>? categoryFks,
      bool? allCategories,
      bool includeSubCategories = false}) {
    return (select(categories)
          ..where((c) => ((includeSubCategories == false
                  ? onlyShowMainCategoryListing(c)
                  : const Constant(true)) &
              (allCategories != false
                  ? const Constant(true)
                  : c.categoryPk.isIn(categoryFks ?? []))))
          ..orderBy([(c) => OrderingTerm.asc(c.order)])
          ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET))
        .get();
  }

  Future<List<String>> getAllCategoryPks(
      {int? limit,
      int? offset,
      List<String>? categoryFks,
      bool? allCategories}) {
    return (select(categories)
          ..where((c) => onlyShowMainCategoryListing(categories))
          ..orderBy([(c) => OrderingTerm.asc(c.order)])
          ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET))
        .get()
        .then(
            (result) => result.map((category) => category.categoryPk).toList());
  }

  Future<int> getAmountOfCategories() async {
    return (await (select(categories)
              ..where((c) => onlyShowMainCategoryListing(c)))
            .get())
        .length;
  }

  Future<int> getAmountOfSubCategories(String mainCategoryPk) async {
    return (await (select(categories)
              ..where((c) => c.mainCategoryPk.equals(mainCategoryPk)))
            .get())
        .length;
  }

  Future moveCategory(String categoryPk, int newPosition, int oldPosition,
      {String? mainCategoryPk}) async {
    List<TransactionCategory> categoriesList = await (select(categories)
          ..where((c) => mainCategoryPk == null
              ? onlyShowMainCategoryListing(c)
              : c.mainCategoryPk.equals(mainCategoryPk))
          ..orderBy([(c) => OrderingTerm.asc(c.order)]))
        .get();
    await batch((batch) {
      if (newPosition > oldPosition) {
        for (TransactionCategory category in categoriesList) {
          batch.update(
            categories,
            CategoriesCompanion(
              order: Value(category.order - 1),
              dateTimeModified: Value(DateTime.now()),
            ),
            where: (c) =>
                c.categoryPk.equals(category.categoryPk) &
                c.order.isBiggerOrEqualValue(oldPosition) &
                c.order.isSmallerOrEqualValue(newPosition),
          );
        }
      } else {
        for (TransactionCategory category in categoriesList) {
          batch.update(
            categories,
            CategoriesCompanion(
              order: Value(category.order + 1),
              dateTimeModified: Value(DateTime.now()),
            ),
            where: (c) =>
                c.categoryPk.equals(category.categoryPk) &
                c.order.isBiggerOrEqualValue(newPosition) &
                c.order.isSmallerOrEqualValue(oldPosition),
          );
        }
      }
      batch.update(
        categories,
        CategoriesCompanion(
          order: Value(newPosition),
          dateTimeModified: Value(DateTime.now()),
        ),
        where: (c) => c.categoryPk.equals(categoryPk),
      );
    });
  }

  Future<bool> shiftCategories(int direction, int pastIndexIncluding,
      {String? mainCategoryPk}) async {
    List<TransactionCategory> categoryList = await (select(categories)
          ..where((c) => mainCategoryPk == null
              ? onlyShowMainCategoryListing(c)
              : c.mainCategoryPk.equals(mainCategoryPk))
          ..orderBy([(c) => OrderingTerm.asc(c.order)]))
        .get();
    if (direction == -1 || direction == 1) {
      for (TransactionCategory category in categoryList) {
        await (update(categories)
              ..where(
                (c) =>
                    c.order.isBiggerOrEqualValue(pastIndexIncluding) &
                    c.categoryPk.equals(category.categoryPk),
              ))
            .write(
          CategoriesCompanion(
            order: Value(category.order + direction),
            dateTimeModified: Value(DateTime.now()),
          ),
        );
      }
    } else {
      return false;
    }
    return true;
  }

  //delete category given key
  Future deleteCategory(String categoryPk, int order) async {
    await deleteCategoryTitles(categoryPk);
    await deleteCategoryTransactions(categoryPk);
    await unAssignSubCategoryFromTransactions(categoryPk);
    await deleteCategoryBudgetLimitsInCategory(categoryPk);
    // List<Transaction> sharedTransactionsInCategory =
    //     await getAllTransactionsSharedInCategory(categoryPk);
    // print(sharedTransactionsInCategory);
    // await Future.wait([
    //   for (Transaction transaction in sharedTransactionsInCategory)
    //     // delete shared transactions one by one, need to update the server
    //     deleteTransaction(transaction.transactionPk)
    // ]);
    TransactionCategory category = await getCategoryInstance(categoryPk);
    if (category.mainCategoryPk != null) {
      // a subcategory
      await shiftCategories(-1, order, mainCategoryPk: category.mainCategoryPk);
    } else {
      await shiftCategories(-1, order);
    }
    // print("DELETING");
    // print(categoryPk);
    await createDeleteLog(DeleteLogType.TransactionCategory, categoryPk);
    // Delete any category with same key, or subcategory with that key
    return (delete(categories)
          ..where((c) =>
              c.categoryPk.equals(categoryPk) |
              c.mainCategoryPk.equals(categoryPk)))
        .go();
  }

  Future mergeAndDeleteSubCategory(TransactionCategory subCategoryFrom,
      TransactionCategory subCategoryTo) async {
    List<Transaction> transactionsToUpdate =
        await getAllTransactionsFromSubCategory(subCategoryFrom.categoryPk);

    List<Transaction> transactionsEdited = [];
    for (Transaction transaction in transactionsToUpdate) {
      transactionsEdited.add(transaction.copyWith(
          subCategoryFk: Value(subCategoryTo.categoryPk),
          dateTimeModified: Value(DateTime.now())));
    }
    await updateBatchTransactionsOnly(transactionsEdited);

    // Delete the old subcategory
    await database.deleteCategory(
      subCategoryFrom.categoryPk,
      subCategoryFrom.order,
    );
  }

  Future makeMainCategoryIntoSubcategory(
      TransactionCategory categoryFrom, TransactionCategory categoryTo) async {
    List<Transaction> transactionsToUpdate =
        await getAllTransactionsFromCategory(categoryFrom.categoryPk);
    List<Transaction> transactionsEdited = [];
    for (Transaction transaction in transactionsToUpdate) {
      transactionsEdited.add(transaction.copyWith(
          categoryFk: categoryTo.categoryPk,
          subCategoryFk: Value(categoryFrom.categoryPk),
          dateTimeModified: Value(DateTime.now())));
    }
    await updateBatchTransactionsOnly(transactionsEdited);

    await shiftCategories(-1, categoryFrom.order);

    await database.createOrUpdateCategory(
      categoryFrom.copyWith(
        mainCategoryPk: Value(categoryTo.categoryPk),
        order: await database.getAmountOfSubCategories(categoryTo.categoryPk),
      ),
    );
  }

  Future makeSubcategoryIntoMainCategory(
      TransactionCategory categoryFrom) async {
    List<Transaction> transactionsToUpdate =
        await getAllTransactionsFromSubCategory(categoryFrom.categoryPk);
    List<Transaction> transactionsEdited = [];
    for (Transaction transaction in transactionsToUpdate) {
      transactionsEdited.add(
        transaction.copyWith(
          categoryFk: categoryFrom.categoryPk,
          subCategoryFk: const Value(null),
          dateTimeModified: Value(DateTime.now()),
        ),
      );
    }
    await updateBatchTransactionsOnly(transactionsEdited);

    await shiftCategories(-1, categoryFrom.order,
        mainCategoryPk: categoryFrom.mainCategoryPk);

    await database.createOrUpdateCategory(
      categoryFrom.copyWith(
        mainCategoryPk: const Value(null),
        order: await database.getAmountOfCategories(),
      ),
    );
  }

  Future mergeAndDeleteCategory(
      TransactionCategory categoryFrom, TransactionCategory categoryTo) async {
    List<Transaction> transactionsToUpdate =
        await getAllTransactionsFromCategory(categoryFrom.categoryPk);
    // This is good for shared budgets, but shared is discontinued
    // for (Transaction transaction in transactionsToUpdate) {
    //   Transaction transactionEdited =
    //       transaction.copyWith(categoryFk: categoryTo.categoryPk);
    //   await database.createOrUpdateTransaction(transactionEdited);
    // }
    List<Transaction> transactionsEdited = [];
    for (Transaction transaction in transactionsToUpdate) {
      transactionsEdited.add(transaction.copyWith(
          categoryFk: categoryTo.categoryPk,
          subCategoryFk: Value(transaction.subCategoryFk),
          dateTimeModified: Value(DateTime.now())));
    }
    await updateBatchTransactionsOnly(transactionsEdited);

    List<TransactionAssociatedTitle> associatedTitlesToUpdate =
        await getAllAssociatedTitlesInCategory(categoryFrom.categoryPk);
    List<TransactionAssociatedTitle> associatedTitlesEdited = [];
    for (TransactionAssociatedTitle title in associatedTitlesToUpdate) {
      associatedTitlesEdited.add(title.copyWith(
          categoryFk: categoryTo.categoryPk,
          dateTimeModified: Value(DateTime.now())));
    }
    await updateBatchAssociatedTitlesOnly(associatedTitlesEdited);

    // Move all subcategories into the new category
    List<TransactionCategory> allSubCategories = await database
        .getAllSubCategoriesOfMainCategory(categoryFrom.categoryPk);
    List<TransactionCategory> categoriesEdited = [];
    int order =
        await database.getAmountOfSubCategories(categoryFrom.categoryPk);
    for (TransactionCategory category in allSubCategories) {
      categoriesEdited.add(
        category.copyWith(
          mainCategoryPk: Value(categoryTo.categoryPk),
          dateTimeModified: Value(DateTime.now()),
          order: order,
        ),
      );
      order = order + 1;
    }
    await updateBatchCategoriesOnly(categoriesEdited);

    // Delete the old category
    await database.deleteCategory(categoryFrom.categoryPk, categoryFrom.order);
  }

  Stream<List<CategoryWithTotal>> totalCategoryTotalStream(
      List<Stream<List<CategoryWithTotal>>> mergedStreams) {
    return StreamZip(mergedStreams).map((lists) {
      final Map<String, CategoryWithTotal> categoryTotals = {};
      for (final list in lists) {
        for (final item in list) {
          categoryTotals[item.category.categoryPk] = CategoryWithTotal(
            category: item.category,
            total: item.total +
                (categoryTotals[item.category.categoryPk]?.total ?? 0),
            transactionCount: item.transactionCount +
                (categoryTotals[item.category.categoryPk]?.transactionCount ??
                    0),
            categoryBudgetLimit: item.categoryBudgetLimit,
          );
        }
      }
      List<CategoryWithTotal> categoryWithTotalsSorted = categoryTotals.values
          .toList()
        ..sort((a, b) => b.total.abs().compareTo(a.total.abs()));
      return categoryWithTotalsSorted;
    });
  }

  // get total amount spent in each day
  Stream<double?> watchTotalSpentInTimeRangeFromCategories(
      {required AllWallets allWallets,
      required DateTime start,
      required DateTime end,
      required List<String>? categoryFks,
      required List<String>? categoryFksExclude,
      required List<BudgetTransactionFilters>? budgetTransactionFilters,
      required List<String>? memberTransactionFilters,
      bool allCashFlow = false,
      String? onlyShowTransactionsBelongingToBudgetPk,
      Budget? budget}) {
    DateTime startDate = start.justDay();
    DateTime endDate = end.justDay();
    List<Stream<double?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt =
          transactions.amount.sum(filter: transactions.paid.equals(true));

      JoinedSelectStatement<$TransactionsTable, Transaction> query =
          (selectOnly(transactions)
            ..addColumns([totalAmt])
            ..where(
              isInCategory(transactions, categoryFks, categoryFksExclude) &
                  onlyShowBasedOnTimeRange(
                      transactions, startDate, endDate, budget) &
                  // (allCashFlow
                  //     ? transactions.income.isIn([true, false])
                  //     : transactions.income.equals(false)) &
                  onlyShowBasedOnWalletFks(transactions, budget?.walletFks) &
                  onlyShowIfNotExcludedFromBudget(
                      transactions, budget?.budgetPk) &
                  onlyShowIfCertainBudget(
                      transactions, onlyShowTransactionsBelongingToBudgetPk) &
                  transactions.walletFk.equals(wallet.walletPk) &
                  onlyShowIfFollowsFilters(transactions,
                      budget: budget,
                      budgetTransactionFilters: budgetTransactionFilters,
                      memberTransactionFilters: memberTransactionFilters),
            ));

      mergedStreams.add(query
          .map(((row) =>
              (row.read(totalAmt) ?? 0) *
              (amountRatioToPrimaryCurrency(allWallets, wallet.currency))))
          .watchSingle());
    }
    return totalDoubleStream(mergedStreams);
  }

  Expression<bool> isInCategory(
      tbl, List<String>? categoryFks, List<String>? categoryFksExclude) {
    if ((categoryFks ?? []).isEmpty) categoryFks = null;
    if ((categoryFksExclude ?? []).isEmpty) categoryFksExclude = null;
    return categoryFks == null && categoryFksExclude == null
        ? tbl.categoryFk.isNotNull()
        : categoryFks != null && categoryFksExclude == null
            ? tbl.categoryFk.isIn(categoryFks)
            : categoryFks == null && categoryFksExclude != null
                ? tbl.categoryFk.isNotIn(categoryFksExclude)
                : tbl.categoryFk.isIn(categoryFks ?? []) &
                    tbl.categoryFk.isNotIn(categoryFksExclude ?? []);
  }

  bool isInCategoryCheck(String categoryFk, List<String>? categoryFks,
      List<String>? categoryFksExclude) {
    if ((categoryFks ?? []).isEmpty) categoryFks = null;
    if ((categoryFksExclude ?? []).isEmpty) categoryFksExclude = null;
    return categoryFks == null && categoryFksExclude == null
        ? true
        : categoryFks != null && categoryFksExclude == null
            ? categoryFks.contains(categoryFk)
            : categoryFks == null && categoryFksExclude != null
                ? categoryFksExclude.contains(categoryFk) == false
                : (categoryFks ?? []).contains(categoryFk) &&
                    (categoryFksExclude ?? []).contains(categoryFk) == false;
  }

  Expression<bool> onlyShowBasedOnCategoryFks($TransactionsTable tbl,
      List<String>? categoryFks, List<String>? categoryFksExclude) {
    return isInCategory(tbl, categoryFks, categoryFksExclude);
  }

  Expression<bool> onlyShowBasedOnExcludedCategoryFks(
      $TransactionsTable tbl, List<String>? categoryFksExclude) {
    return isInCategory(tbl, null, categoryFksExclude);
  }

  Expression<bool> onlyShowBasedOnSubcategoryFks(
      $TransactionsTable tbl, List<String>? subCategoryFks) {
    return subCategoryFks == null
        ? tbl.subCategoryFk.isNull()
        : subCategoryFks.isEmpty
            ? const Constant(true)
            : tbl.subCategoryFk.isIn(subCategoryFks);
  }

  Expression<bool> onlyShowMainCategoryListing($CategoriesTable tbl) {
    return tbl.mainCategoryPk.isNull();
  }

  // The total amount of that category will always be that last column
  // print(snapshot.data![0].rawData.data["transactions.category_fk"]);
  // print(snapshot.data![0].rawData.data["c" + (snapshot.data![0].rawData.data.length).toString()]);
  Stream<List<CategoryWithTotal>>
      watchTotalSpentInEachCategoryInTimeRangeFromCategories({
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
    bool includeAllSubCategories = false,
    // if a transaction does not have a subcategory assigned, does it show up in the total?
    bool countUnassignedTransactions = false,
    String cycleSettingsExtension = "",
    SearchFilters? searchFilters,
    DateTimeRange? forcedDateTimeRange,
    bool paidOnly = true,
  }) {
    DateTime startDate = start.justDay();
    DateTime endDate = end.justDay();
    List<Stream<List<CategoryWithTotal>>> mergedStreams = [];

    for (TransactionWallet wallet in allWallets.list) {
      if (walletPks != null && walletPks.contains(wallet.walletPk) == false) {
        continue;
      }
      final totalAmt = transactions.amount.sum(
          filter: (paidOnly == true
              ? transactions.paid.equals(true)
              : const Constant(true)));
      final totalCount = transactions.transactionPk.count();

      final query = (select(transactions)
        ..where((tbl) {
          // This query should match that of the one above!
          // watchTotalOfBudget
          // If you make changes to this, make changes here: watchTotalOfBudget
          return onlyShowIfFollowsSearchFilters(
                tbl,
                searchFilters,
                joinedWithSubcategoriesTable: null,
                joinedWithCategories: false,
                joinedWithBudgets: false,
                joinedWithObjectives: false,
                joinedWithObjectiveLoans: null,
              ) &
              onlyShowBasedOnTimeRange(transactions, startDate, endDate, budget,
                  allTime: allTime) &
              isInCategory(tbl, categoryFks, categoryFksExclude) &
              onlyShowBasedOnWalletFks(tbl, budget?.walletFks) &
              onlyShowIfNotBalanceCorrection(transactions, isIncome) &
              onlyShowIfFollowCustomPeriodCycle(
                transactions,
                followCustomPeriodCycle,
                cycleSettingsExtension: cycleSettingsExtension,
                forcedDateTimeRange: forcedDateTimeRange,
              ) &
              // evaluateIfNull(tbl.income.equals(income ?? false), income, true) &
              transactions.walletFk.equals(wallet.walletPk) &
              onlyShowIfFollowsFilters(tbl,
                  budget: budget,
                  budgetTransactionFilters: budgetTransactionFilters,
                  memberTransactionFilters: memberTransactionFilters) &
              onlyShowIfMember(tbl, member) &
              onlyShowBasedOnIncome(tbl, isIncome) &
              onlyShowIfNotExcludedFromBudget(tbl, budget?.budgetPk) &
              onlyShowIfCertainBudget(
                  tbl, onlyShowTransactionsBelongingToBudgetPk) &
              (mainCategoryPkIfSubCategories == null
                  ? const Constant(true)
                  : transactions.categoryFk
                      .equals(mainCategoryPkIfSubCategories));
        })
        ..orderBy([(c) => OrderingTerm.desc(c.dateCreated)]));
      mergedStreams.add((query.join([
        leftOuterJoin(
            categories,
            includeAllSubCategories == true
                ? ((categories.categoryPk
                            .equalsExp(transactions.subCategoryFk) &
                        transactions.subCategoryFk.isNotNull()) |
                    (countUnassignedTransactions == true
                        ? categories.categoryPk
                            .equalsExp(transactions.categoryFk)
                        : (categories.categoryPk
                                .equalsExp(transactions.categoryFk) &
                            transactions.subCategoryFk.isNull())))
                : mainCategoryPkIfSubCategories == null
                    ? categories.categoryPk.equalsExp(transactions.categoryFk)
                    : (categories.categoryPk
                            .equalsExp(transactions.subCategoryFk) |
                        categories.categoryPk
                            .equalsExp(transactions.categoryFk))),
        leftOuterJoin(
            categoryBudgetLimits,
            categoryBudgetLimits.categoryFk.equalsExp(categories.categoryPk) &
                evaluateIfNull(
                    categoryBudgetLimits.budgetFk
                        .equals(budget?.budgetPk ?? "0"),
                    budget,
                    false))
      ])
            ..addColumns([totalAmt, totalCount])
            ..groupBy([categories.categoryPk]))
          // totalCategoryTotalStream takes care of the ordering!
          .map((row) {
        final TransactionCategory category = row.readTable(categories);
        CategoryBudgetLimit? categoryBudgetLimit =
            row.readTableOrNull(categoryBudgetLimits);

        final double total = (row.read(totalAmt) ?? 0) *
            (amountRatioToPrimaryCurrency(allWallets, wallet.currency));
        final int? transactionCount = row.read(totalCount);
        return CategoryWithTotal(
            category: category,
            categoryBudgetLimit: categoryBudgetLimit,
            total: total ?? 0,
            transactionCount: transactionCount ?? -1);
      }).watch());
    }

    return totalCategoryTotalStream(mergedStreams);

    // Stream<List<TransactionCategory>> allCategoriesWatched =
    //     watchAllCategories();

    // return StreamZip(mergedStreams).map((values) {
    //   List<CategoryWithTotal> allCategoriesWithTotals = [];
    //   for (List<CategoryWithTotal> categoriesWithTotal in values) {
    //     allCategoriesWithTotals.addAll(categoriesWithTotal);
    //   }
    //   // Add categories with total amount of 0
    //   allCategoriesWatched
    //       .expand((categories) => categories)
    //       .forEach((TransactionCategory category) {
    //     if (!allCategoriesWithTotals
    //         .any((c) => c.category.categoryPk == category.categoryPk)) {
    //       allCategoriesWithTotals.add(CategoryWithTotal(
    //           category: category, total: 0, transactionCount: 0));
    //     }
    //   });
    //   return allCategoriesWithTotals;
    // });
  }

  Future<List<int?>> getTotalCountOfCategories() async {
    final totalCount = categories.categoryPk.count();
    final query = selectOnly(categories)..addColumns([totalCount]);
    return query.map((row) => row.read(totalCount)).get();
  }

  Stream<double?> getTotalBeforeStartDateInTimeRangeFromCategories(
    DateTime start,
    List<String> categoryFks,
    bool allCategories,
    bool isPaidOnly,
    bool? isIncome,
    List<BudgetTransactionFilters>? budgetTransactionFilters,
    List<String>? memberTransactionFilters, {
    String? member,
    String? onlyShowTransactionsBelongingToBudgetPk,
    Budget? budget,
    List<String>? walletPks,
    required AllWallets allWallets,
    bool followCustomPeriodCycle = false,
    String cycleSettingsExtension = "",
    SearchFilters? searchFilters,
    DateTimeRange? forcedDateTimeRange,
  }) {
    // the date, which acts as the end point and everything before this day is inclusive
    // for onlyShowBasedOnTimeRange, but we don't want to include this day
    DateTime startDate = start.justDay(dayOffset: -1);
    List<Stream<double?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt = transactions.amount.sum(
          filter:
              evaluateIfNull(transactions.paid.equals(true), isPaidOnly, true));
      final query = selectOnly(transactions)
        ..addColumns([totalAmt])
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
            onlyShowIfFollowCustomPeriodCycle(
              transactions,
              followCustomPeriodCycle,
              cycleSettingsExtension: cycleSettingsExtension,
              forcedDateTimeRange: forcedDateTimeRange,
            ) &
            evaluateIfNull(transactions.categoryFk.isIn(categoryFks),
                categoryFks.isEmpty ? null : true, true) &
            onlyShowIfFollowsFilters(transactions,
                budget: budget,
                budgetTransactionFilters: budgetTransactionFilters,
                memberTransactionFilters: memberTransactionFilters) &
            onlyShowBasedOnTimeRange(transactions, null, startDate, budget) &
            onlyShowIfMember(transactions, member) &
            onlyShowIfNotExcludedFromBudget(transactions, budget?.budgetPk) &
            onlyShowIfCertainBudget(
                transactions, onlyShowTransactionsBelongingToBudgetPk) &
            onlyShowBasedOnWalletFks(transactions, walletPks) &
            onlyShowBasedOnIncome(transactions, isIncome));
      mergedStreams.add(query
          .map((row) =>
              (row.read(totalAmt) ?? 0) *
              (amountRatioToPrimaryCurrency(allWallets, wallet.currency)))
          .watchSingle());
    }
    return totalDoubleStream(mergedStreams);
  }
}
