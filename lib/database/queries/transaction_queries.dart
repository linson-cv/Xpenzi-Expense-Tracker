part of '../tables.dart';

extension TransactionQueries on FinanceDatabase {
  // Future<bool> updateDateCreatedColumn() async {
  //   List<Transaction> transactionsList = await (select(transactions)).get();

  //   await batch((batch) {
  //     for (Transaction transaction in transactionsList) {
  //       batch.update(
  //         transactions,
  //         TransactionsCompanion(
  //           dateCreated: Value(
  //             DateTime(
  //               transaction.dateCreated.year,
  //               transaction.dateCreated.month,
  //               transaction.dateCreated.day,
  //               transaction.dateTimeCreated?.hour ?? 0,
  //               transaction.dateTimeCreated?.minute ?? 0,
  //             ),
  //           ),
  //         ),
  //         where: (t) => t.transactionPk.equals(transaction.transactionPk),
  //       );
  //     }
  //   });
  //   return true;
  // }

  // get all filtered transactions from earliest to oldest date created, paginated
  // Stream<List<Transaction>> watchAllTransactionsFiltered(
  //     {int? categoryPk, String? itemPk, int? limit, int? offset}) {
  //   return (categoryPk != null
  //           ? (select(transactions)
  //             ..where((tbl) => tbl.categoryFk.equals(categoryPk)))
  //           : itemPk != null
  //               ? (select(transactions)
  //                 ..where((tbl) => tbl.labelFks.contains(itemPk)))
  //               : select(transactions)
  //         ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)])
  //         ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET))
  //       .watch();
  // }

  //get transactions that occurred on a given date
  (Stream<List<Transaction>>, Future<List<Transaction>>) getTransactionWithDate(
      DateTime date) {
    final SimpleSelectStatement<$TransactionsTable, Transaction> query =
        select(transactions)..where((tbl) => tbl.dateCreated.equals(date));
    return (query.watch(), query.get());
  }

  // get the net total of the list of transactions that would come before a start date (i.e. total net at that point in time)
  // Used for net date banner total setting
  Stream<double?> watchTotalNetBeforeStartDateTransactionCategoryWithDay({
    required AllWallets allWallets,
    DateTime? start,
    required DateTime? end,
    String search = "",
    // Search will be ignored... if these params are passed in
    List<String>? categoryFks,
    List<String>? categoryFksExclude,
    List<String> walletFks = const [],
    required List<BudgetTransactionFilters>? budgetTransactionFilters,
    required List<String>? memberTransactionFilters,
    String? member,
    String? onlyShowTransactionsBelongingToBudgetPk,
    SearchFilters? searchFilters,
    int? limit,
    Budget? budget,
  }) {
    final $CategoriesTable subCategories = alias(categories, 'subCategories');
    final $ObjectivesTable objectiveLoans = alias(objectives, 'objectiveLoans');

    // the date, which acts as the end point and everything before this day is inclusive
    // for onlyShowBasedOnTimeRange, but we don't want to include this day
    List<Stream<double?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt =
          transactions.amount.sum(filter: transactions.paid.equals(true));
      final query = selectOnly(transactions)
        ..join([
          innerJoin(categories,
              categories.categoryPk.equalsExp(transactions.categoryFk)),
          leftOuterJoin(
            budgets,
            budgets.budgetPk.equalsExp(transactions.sharedReferenceBudgetPk),
          ),
          leftOuterJoin(
            objectives,
            objectives.objectivePk.equalsExp(transactions.objectiveFk),
          ),
          leftOuterJoin(
            objectiveLoans,
            objectiveLoans.objectivePk.equalsExp(transactions.objectiveLoanFk),
          ),
          leftOuterJoin(subCategories,
              subCategories.categoryPk.equalsExp(transactions.subCategoryFk)),
        ])
        ..addColumns([totalAmt])
        ..where(transactions.walletFk.equals(wallet.walletPk) &
            // If we use a budget time period,
            // Only calculate the net spending within that period!
            (end == null
                ? onlyShowBasedOnTimeRange(transactions, start, end, budget)
                : budget == null
                    // Does this need to be isSmallerThanValue?
                    ? transactions.dateCreated.isSmallerOrEqualValue(end)
                    : onlyShowBasedOnTimeRange(
                        transactions, start, end, budget)) &
            // Should match that of getTransactionCategoryWithDay
            onlyShowTransactionBasedOnSearchQuery(
              transactions,
              search,
              withCategories: true,
              joinedWithSubcategoriesTable: subCategories,
              withBudgets: true,
              withObjectives: true,
              joinedWithObjectiveLoans: objectiveLoans,
            ) &
            // Pass in the subcategories table so we can search name based on subcategory
            onlyShowIfFollowsSearchFilters(
              transactions,
              searchFilters,
              joinedWithSubcategoriesTable: subCategories,
              joinedWithObjectiveLoans: objectiveLoans,
              joinedWithBudgets: true,
              joinedWithCategories: true,
              joinedWithObjectives: true,
            ) &
            onlyShowIfFollowsFilters(transactions,
                budget: budget,
                budgetTransactionFilters: budgetTransactionFilters,
                memberTransactionFilters: memberTransactionFilters) &
            onlyShowBasedOnExcludedCategoryFks(
                transactions, categoryFksExclude) &
            (onlyShowBasedOnCategoryFks(
                    transactions, categoryFks, categoryFksExclude) |
                onlyShowBasedOnSubcategoryFks(transactions, categoryFks)) &
            onlyShowBasedOnWalletFks(transactions, walletFks) &
            onlyShowIfMember(transactions, member) &
            onlyShowIfNotExcludedFromBudget(transactions, budget?.budgetPk) &
            onlyShowIfCertainBudget(
                transactions, onlyShowTransactionsBelongingToBudgetPk));
      mergedStreams.add(query
          .map((row) =>
              (row.read(totalAmt) ?? 0) *
              (amountRatioToPrimaryCurrency(allWallets, wallet.currency)))
          .watchSingle());
    }
    return totalDoubleStream(mergedStreams);
  }

  //get transactions that occurred on a given day and category
  Stream<List<TransactionWithCategory>> getTransactionCategoryWithDay(
    DateTime? start,
    DateTime? end, {
    String search = "",
    // Search will be ignored... if these params are passed in
    List<String>? categoryFks,
    List<String>? categoryFksExclude,
    List<String> walletFks = const [],
    required List<BudgetTransactionFilters>? budgetTransactionFilters,
    required List<String>? memberTransactionFilters,
    String? member,
    String? onlyShowTransactionsBelongingToBudgetPk,
    SearchFilters? searchFilters,
    int? limit,
    Budget? budget,
  }) {
    final $CategoriesTable subCategories = alias(categories, 'subCategories');
    final $ObjectivesTable objectiveLoans = alias(objectives, 'objectiveLoans');
    JoinedSelectStatement<HasResultSet, dynamic> query;

    query = select(transactions).join([
      innerJoin(
          categories, categories.categoryPk.equalsExp(transactions.categoryFk)),
      leftOuterJoin(
        budgets,
        budgets.budgetPk.equalsExp(transactions.sharedReferenceBudgetPk),
      ),
      leftOuterJoin(
        objectives,
        objectives.objectivePk.equalsExp(transactions.objectiveFk),
      ),
      leftOuterJoin(
        objectiveLoans,
        objectiveLoans.objectivePk.equalsExp(transactions.objectiveLoanFk),
      ),
      leftOuterJoin(subCategories,
          subCategories.categoryPk.equalsExp(transactions.subCategoryFk)),
    ])
      ..limit(limit ?? DEFAULT_LIMIT, offset: null)
      ..orderBy([
        if (searchFilters?.sortOption == TransactionSortOption.amount)
          OrderingTerm(
            expression: transactions.amount,
            mode: searchFilters?.sortAscending == true
                ? OrderingMode.asc
                : OrderingMode.desc,
          )
        else if (searchFilters?.sortOption == TransactionSortOption.title)
          OrderingTerm(
            expression: transactions.name,
            mode: searchFilters?.sortAscending == true
                ? OrderingMode.asc
                : OrderingMode.desc,
          )
        else if (searchFilters?.sortOption == TransactionSortOption.dateUpdated)
          OrderingTerm(
            expression: transactions.dateTimeModified,
            mode: searchFilters?.sortAscending == true
                ? OrderingMode.asc
                : OrderingMode.desc,
          )
        else
          OrderingTerm(
            expression: transactions.dateCreated,
            mode: searchFilters?.sortAscending == true
                ? OrderingMode.asc
                : OrderingMode.desc,
          ),
        OrderingTerm.desc(transactions.dateCreated),
      ])
      ..where(
        // Should match that of getTransactionCategoryWithDay
        onlyShowTransactionBasedOnSearchQuery(transactions, search,
                withCategories: true,
                joinedWithSubcategoriesTable: subCategories,
                withBudgets: true,
                withObjectives: true,
                joinedWithObjectiveLoans: objectiveLoans) &
            // Pass in the subcategories table so we can search name based on subcategory
            onlyShowIfFollowsSearchFilters(
              transactions,
              searchFilters,
              joinedWithSubcategoriesTable: subCategories,
              joinedWithBudgets: true,
              joinedWithCategories: true,
              joinedWithObjectives: true,
              joinedWithObjectiveLoans: objectiveLoans,
            ) &
            onlyShowIfFollowsFilters(transactions,
                budget: budget,
                budgetTransactionFilters: budgetTransactionFilters,
                memberTransactionFilters: memberTransactionFilters) &
            onlyShowBasedOnTimeRange(transactions, start, end, budget) &
            onlyShowBasedOnExcludedCategoryFks(
                transactions, categoryFksExclude) &
            (onlyShowBasedOnCategoryFks(
                    transactions, categoryFks, categoryFksExclude) |
                onlyShowBasedOnSubcategoryFks(transactions, categoryFks)) &
            onlyShowBasedOnWalletFks(transactions, walletFks) &
            onlyShowIfMember(transactions, member) &
            //onlyShowIfNotExcludedFromBudget(transactions, budget?.budgetPk) &
            onlyShowIfCertainBudget(
                transactions, onlyShowTransactionsBelongingToBudgetPk),
      );

    return query.watch().map((rows) => rows.map((row) {
          Transaction transaction = row.readTable(transactions);
          if (budget?.budgetPk != null &&
              transaction.budgetFksExclude != null &&
              transaction.budgetFksExclude?.contains(budget?.budgetPk) ==
                  true) {
            transaction = transaction.copyWith(paid: false);
          }
          return TransactionWithCategory(
            category: row.readTable(categories),
            transaction: transaction,
            budget: row.readTableOrNull(budgets),
            objective: row.readTableOrNull(objectives),
            subCategory: row.readTableOrNull(subCategories),
            objectiveLoan: row.readTableOrNull(objectiveLoans),
          );
        }).toList());
  }

  Expression<bool> isOnDay(
      GeneratedColumn<DateTime> dateColumn, DateTime date) {
    return dateColumn.isBetweenValues(date.justDay(),
        date.justDay(dayOffset: 1).subtract(const Duration(milliseconds: 1)));
  }

  Stream<RangeValues> getHighestLowestAmount(SearchFilters searchFilters) {
    final max = transactions.amount.max();
    final min = transactions.amount.min();
    final query = selectOnly(transactions)
      ..where(onlyShowIfFollowsSearchFilters(
        transactions,
        searchFilters,
        joinedWithBudgets: false,
        joinedWithCategories: false,
        joinedWithObjectives: false,
        joinedWithSubcategoriesTable: null,
        joinedWithObjectiveLoans: null,
      ))
      ..addColumns([max, min]);
    return query
        .map((row) => RangeValues(row.read(min) ?? 0, row.read(max) ?? 0))
        .watchSingle();
  }

  // Unused
  Stream<List<DateTime?>> getUniqueDates({
    required DateTime? start,
    required DateTime? end,
    String search = "",
    // Search will be ignored... if these params are passed in
    List<String>? categoryFks,
    List<String>? categoryFksExclude,
    List<String> walletFks = const [],
    bool? income,
    required List<BudgetTransactionFilters>? budgetTransactionFilters,
    required List<String>? memberTransactionFilters,
    String? member,
    String? onlyShowTransactionsBelongingToBudgetPk,
    Budget? budget,
    int? limit,
    SearchFilters? searchFilters,
  }) {
    DateTime? startDate = start?.justDay();
    DateTime? endDate = end?.justDay();
    final $CategoriesTable subCategories = alias(categories, 'subCategories');

    final query = selectOnly(transactions, distinct: true)
      ..join([
        leftOuterJoin(categories,
            categories.categoryPk.equalsExp(transactions.categoryFk)),
        leftOuterJoin(subCategories,
            subCategories.categoryPk.equalsExp(transactions.subCategoryFk)),
      ])
      ..orderBy([OrderingTerm.desc(transactions.dateCreated)])
      ..where(
        onlyShowTransactionBasedOnSearchQuery(transactions, search,
                withCategories: true,
                joinedWithSubcategoriesTable: subCategories,
                joinedWithObjectiveLoans: null) &
            onlyShowIfFollowsSearchFilters(
              transactions,
              searchFilters,
              joinedWithCategories: true,
              joinedWithSubcategoriesTable: subCategories,
              joinedWithBudgets: false,
              joinedWithObjectives: false,
              joinedWithObjectiveLoans: null,
            ) &
            onlyShowIfFollowsFilters(transactions,
                budget: budget,
                budgetTransactionFilters: budgetTransactionFilters,
                memberTransactionFilters: memberTransactionFilters) &
            onlyShowBasedOnTimeRange(transactions, startDate, endDate, budget) &
            onlyShowBasedOnExcludedCategoryFks(
                transactions, categoryFksExclude) &
            (onlyShowBasedOnCategoryFks(
                    transactions, categoryFks, categoryFksExclude) |
                onlyShowBasedOnSubcategoryFks(transactions, categoryFks)) &
            onlyShowBasedOnWalletFks(transactions, walletFks) &
            onlyShowBasedOnIncome(transactions, income) &
            onlyShowIfMember(transactions, member) &
            onlyShowIfNotExcludedFromBudget(transactions, budget?.budgetPk) &
            onlyShowIfCertainBudget(
                transactions, onlyShowTransactionsBelongingToBudgetPk),
      )
      ..addColumns([transactions.dateCreated])
      ..where(transactions.dateCreated.isNotNull())
      ..limit(limit ?? DEFAULT_LIMIT, offset: null);

    if (limit == null) {
      return query.map((row) => row.read(transactions.dateCreated)).watch();
    } else {
      return query
          .map((row) => row.read(transactions.dateCreated))
          .watch()
          .map((list) => list.reversed.toList());
    }
  }

  // Stream<List<TransactionWithCategory>> getTransactionCategoryWithMonth(
  //   DateTime date, {
  //   String search = "",
  //   // Search will be ignored... if these params are passed in
  //   List<String> categoryFks = const [],
  // }) {
  //   JoinedSelectStatement<HasResultSet, dynamic> query;
  //   if (categoryFks.length > 0) {
  //     query = (select(transactions)
  //           ..where((tbl) {
  //             final dateCreated = tbl.dateCreated;
  //             return isOnDay(dateCreated, date) &
  //                 tbl.categoryFk.isIn(categoryFks);
  //           }))
  //         .join([
  //       leftOuterJoin(categories,
  //           categories.categoryPk.equalsExp(transactions.categoryFk))
  //     ]);
  //   } else if (search == "") {
  //     query = (select(transactions)
  //           ..where((tbl) {
  //             final dateCreated = tbl.dateCreated;
  //             return isOnDay(dateCreated, date);
  //           }))
  //         .join([
  //       leftOuterJoin(categories,
  //           categories.categoryPk.equalsExp(transactions.categoryFk))
  //     ]);
  //   } else {
  //     query = ((select(transactions)
  //           ..where((tbl) {
  //             final dateCreated = tbl.dateCreated;
  //             return isOnDay(dateCreated, date);
  //           }))
  //         .join([
  //       innerJoin(categories,
  //           categories.categoryPk.equalsExp(transactions.categoryFk))
  //     ]))
  //       ..where(categories.name.lower().like("%" + search.toLowerCase() + "%") |
  //           transactions.name.like("%" + search + "%"));
  //   }

  //   return query.watch().map((rows) => rows.map((row) {
  //         return TransactionWithCategory(
  //             category: row.readTable(categories),
  //             transaction: row.readTable(transactions));
  //       }).toList());
  // }

  //get the days that a transaction occurs on, specify search term, categories, or time period to list these
  // Stream<List<DateTime?>> watchDatesOfTransaction(
  //     {DateTime? startDate,
  //     DateTime? endDate,
  //     String search = "",
  //     // Search will be ignored... if these params are passed in
  //     List<String> categoryFks = const []}) {
  //   if (categoryFks.length > 0) {
  //     final query = (select(transactions)
  //       ..where((tbl) {
  //         if (startDate != null && endDate != null) {
  //           return tbl.dateCreated.isBiggerOrEqualValue(startDate) &
  //               tbl.dateCreated.isSmallerOrEqualValue(endDate) &
  //               tbl.categoryFk.isIn(categoryFks);
  //         } else {
  //           return tbl.categoryFk.isIn(categoryFks);
  //         }
  //       })
  //       ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)]));
  //     DateTime previousDate = DateTime.now();
  //     return query.map((tbl) {
  //       DateTime currentDate = tbl.dateCreated.justDay();
  //       if (previousDate != currentDate) {
  //         previousDate = currentDate;
  //         return currentDate;
  //       } else {
  //         previousDate = currentDate;
  //         return null;
  //       }
  //     }).watch();
  //   } else if (search == "") {
  //     final query = (select(transactions)
  //       ..where((tbl) {
  //         if (startDate != null && endDate != null) {
  //           return tbl.dateCreated.isBiggerOrEqualValue(startDate) &
  //               tbl.dateCreated.isSmallerOrEqualValue(endDate);
  //         } else {
  //           return tbl.walletFk.isNotNull();
  //         }
  //       })
  //       ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)]));
  //     DateTime previousDate = DateTime.now();
  //     return query.map((tbl) {
  //       DateTime currentDate = tbl.dateCreated.justDay();
  //       if (previousDate != currentDate) {
  //         previousDate = currentDate;
  //         return currentDate;
  //       } else {
  //         previousDate = currentDate;
  //         return null;
  //       }
  //     }).watch();
  //   } else {
  //     final query = ((select(transactions)
  //           ..where((tbl) {
  //             if (startDate != null && endDate != null) {
  //               return tbl.dateCreated.isBiggerOrEqualValue(startDate) &
  //                   tbl.dateCreated.isSmallerOrEqualValue(endDate);
  //             } else {
  //               return tbl.walletFk.isNotNull();
  //             }
  //           })
  //           ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)]))
  //         .join([
  //       innerJoin(categories,
  //           categories.categoryPk.equalsExp(transactions.categoryFk))
  //     ]))
  //       ..where(categories.name.lower().like("%" + search.toLowerCase() + "%") |
  //           transactions.name.like("%" + search + "%"));
  //     DateTime previousDate = DateTime.now();
  //     return query.watch().map((rows) => rows.map((row) {
  //           DateTime currentDate = row.readTable(transactions).dateCreated.justDay();
  //           if (previousDate != currentDate) {
  //             previousDate = currentDate;
  //             return currentDate;
  //           } else {
  //             previousDate = currentDate;
  //             return null;
  //           }
  //         }).toList());
  //   }
  // }

  //watch all transactions sorted by date
  Stream<List<Transaction>> watchAllTransactions(
      {int? limit, DateTime? startDate, DateTime? endDate}) {
    return (select(transactions)
          ..where((tbl) {
            if (startDate != null && endDate != null) {
              return tbl.dateCreated.isBiggerOrEqualValue(startDate) &
                  tbl.dateCreated.isSmallerOrEqualValue(endDate);
            } else {
              return tbl.walletFk.isNotNull();
            }
          })
          ..orderBy([(b) => OrderingTerm.desc(b.dateCreated)])
          ..limit(limit ?? DEFAULT_LIMIT))
        .watch();
  }

  // This gets all overdue subscription transactions
  (Stream<List<Transaction>>, Future<List<Transaction>>) getAllSubscriptions() {
    final query = select(transactions)
      ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)])
      ..where(
        (transaction) =>
            transactions.paid.equals(false) &
            transactions.type
                .equals(TransactionSpecialType.subscription.index) &
            transactions.skipPaid.equals(false),
      );
    return (query.watch(), query.get());
  }

  // This gets all overdue upcoming transactions
  (Stream<List<Transaction>>, Future<List<Transaction>>)
      getAllOverdueUpcomingTransactions() {
    final query = select(transactions)
      ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)])
      ..where(
        (transaction) =>
            transactions.paid.equals(false) &
            transactions.type.equals(TransactionSpecialType.upcoming.index) &
            transactions.skipPaid.equals(false),
      );
    return (query.watch(), query.get());
  }

  // This gets all overdue repetitive transactions
  (Stream<List<Transaction>>, Future<List<Transaction>>)
      getAllOverdueRepetitiveTransactions() {
    final query = select(transactions)
      ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)])
      ..where(
        (transaction) =>
            transactions.paid.equals(false) &
            transactions.type.equals(TransactionSpecialType.repetitive.index) &
            transactions.skipPaid.equals(false),
      );
    return (query.watch(), query.get());
  }

  // This only gets upcoming transactions that are past the current time
  Future<List<Transaction>> getAllUpcomingTransactions(
      {int? limit, DateTime? startDate, DateTime? endDate}) {
    final query = select(transactions)
      ..orderBy([(b) => OrderingTerm.asc(b.dateCreated)])
      ..where((transaction) =>
          transactions.skipPaid.equals(false) &
          transactions.paid.equals(false) &
          transactions.dateCreated
              .isBiggerThanValue(startDate ?? DateTime.now()) &
          transactions.dateCreated.isSmallerThanValue(
              endDate ?? DateTime.now().add(const Duration(days: 1000))) &
          (transactions.type.equals(TransactionSpecialType.subscription.index) |
              transactions.type
                  .equals(TransactionSpecialType.repetitive.index) |
              transactions.type.equals(TransactionSpecialType.upcoming.index)));
    return query.get();
  }

  Stream<List<Transaction>> watchAllUpcomingTransactions(String? searchString,
      {int? limit, DateTime? startDate, DateTime? endDate, bool? isIncome}) {
    final query = select(transactions)
      ..orderBy([(b) => OrderingTerm.asc(b.dateCreated)])
      ..where((transactions) =>
          onlyShowBasedOnIncome(transactions, isIncome) &
          transactions.skipPaid.equals(false) &
          transactions.paid.equals(false) &
          transactions.dateCreated
              .isBiggerThanValue(startDate ?? DateTime.now()) &
          transactions.dateCreated.isSmallerThanValue(
              endDate ?? DateTime.now().add(const Duration(days: 1000))) &
          (transactions.type.equals(TransactionSpecialType.subscription.index) |
              transactions.type
                  .equals(TransactionSpecialType.repetitive.index) |
              transactions.type.equals(TransactionSpecialType.upcoming.index)));
    return query.watch();
  }

  Stream<List<Transaction>> watchAllOverdueUpcomingTransactions(
      bool? isOverdueTransactions,
      {int? limit,
      String? searchString}) {
    final $CategoriesTable subCategories = alias(categories, 'subCategories');
    final query = select(transactions).join([
      innerJoin(
          categories, categories.categoryPk.equalsExp(transactions.categoryFk)),
      leftOuterJoin(subCategories,
          subCategories.categoryPk.equalsExp(transactions.subCategoryFk)),
    ])
      ..orderBy([OrderingTerm.asc(transactions.dateCreated)])
      ..where(onlyShowTransactionBasedOnSearchQuery(
            transactions,
            searchString,
            withCategories: true,
            joinedWithSubcategoriesTable: subCategories,
            joinedWithObjectiveLoans: null,
          ) &
          transactions.skipPaid.equals(false) &
          transactions.paid.equals(false) &
          (isOverdueTransactions == null
              ? const Constant(true)
              : isOverdueTransactions == true
                  ? transactions.dateCreated.isSmallerThanValue(DateTime.now())
                  : transactions.dateCreated
                      .isBiggerThanValue(DateTime.now())) &
          (transactions.type.equals(TransactionSpecialType.subscription.index) |
              transactions.type
                  .equals(TransactionSpecialType.repetitive.index) |
              transactions.type.equals(TransactionSpecialType.upcoming.index)));

    return query.map((row) => row.readTable(transactions)).watch();
  }

  //get dates of all transactions in the month and year
  Stream<List<DateTime>> getTransactionDays(DateTime date) {
    final query = (select(transactions)
      ..where((tbl) {
        final dateCreated = tbl.dateCreated;
        return dateCreated.year.equals(date.year) &
            dateCreated.month.equals(date.month);
      }));

    return query.map((tbl) => tbl.dateCreated.justDay()).watch();
  }

  Future<List<Transaction>> getAllPreviewTransactions() {
    return (select(transactions)
          ..where((tbl) =>
              tbl.methodAdded.equalsValue(MethodAdded.preview) &
              tbl.methodAdded.isNotNull()))
        .get();
  }

  Future<List<Transaction>> getAllNewTransactions(DateTime lastSynced) {
    return (select(transactions)
          ..where((tbl) =>
              tbl.dateTimeModified.isBiggerOrEqualValue(lastSynced) |
              tbl.dateTimeModified.isNull()))
        .get();
  }

  Future<List<TransactionWithCategory>>
      getAllTransactionsWithCategoryWalletBudgetObjectiveSubCategory(
          Expression<bool> Function($TransactionsTable) filter) async {
    final subCategories = alias(categories, 'subCategories');
    final $ObjectivesTable objectiveLoans = alias(objectives, 'objectiveLoans');
    final query = (select(transactions)
          ..where(filter)
          ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)]))
        .join([
      innerJoin(
        categories,
        categories.categoryPk.equalsExp(transactions.categoryFk),
      ),
      innerJoin(
        wallets,
        wallets.walletPk.equalsExp(transactions.walletFk),
      ),
      leftOuterJoin(
        budgets,
        budgets.budgetPk.equalsExp(transactions.sharedReferenceBudgetPk),
      ),
      leftOuterJoin(
        objectives,
        objectives.objectivePk.equalsExp(transactions.objectiveFk),
      ),
      leftOuterJoin(
        objectiveLoans,
        objectiveLoans.objectivePk.equalsExp(transactions.objectiveLoanFk),
      ),
      leftOuterJoin(subCategories,
          subCategories.categoryPk.equalsExp(transactions.subCategoryFk)),
    ]);

    final rows = await query.get();

    return rows.map((row) {
      return TransactionWithCategory(
        category: row.readTable(categories),
        transaction: row.readTable(transactions),
        wallet: row.readTableOrNull(wallets),
        budget: row.readTableOrNull(budgets),
        objective: row.readTableOrNull(objectives),
        subCategory: row.readTableOrNull(subCategories),
        objectiveLoan: row.readTableOrNull(objectiveLoans),
      );
    }).toList();
  }

  Stream<List<MethodAdded?>> watchAllDistinctMethodAdded(
      {SearchFilters? searchFilters}) {
    final query = selectOnly(transactions, distinct: true)
      ..addColumns([transactions.methodAdded])
      ..where(onlyShowIfFollowsSearchFilters(
        transactions,
        searchFilters,
        joinedWithSubcategoriesTable: null,
        joinedWithCategories: false,
        joinedWithBudgets: false,
        joinedWithObjectives: false,
        joinedWithObjectiveLoans: null,
      ));
    return query
        .map((row) => row.read(transactions.methodAdded) == null
            ? null
            : MethodAdded.values[row.read(transactions.methodAdded) ?? 0])
        .watch();
  }

  Expression<bool> evaluateIfNull(
      Expression<bool> expression, value, evaluationIfValueNull) {
    if (value == null) return Constant(evaluationIfValueNull);
    return expression;
  }

  Future<Transaction> getTransactionFromRowId(int rowId) {
    return (select(transactions)..where((t) => t.rowId.equals(rowId)))
        .getSingle();
  }

  Transaction cleanseTransactionForLongTermLoan(Transaction transaction) {
    if (transaction.objectiveLoanFk != null) {
      transaction = transaction.copyWith(objectiveFk: const Value(null));
      if (transaction.type == TransactionSpecialType.credit ||
          transaction.type == TransactionSpecialType.debt) {
        transaction = transaction.copyWith(type: const Value(null));
      }
    }
    if (transaction.objectiveFk != null) {
      transaction = transaction.copyWith(objectiveLoanFk: const Value(null));
    }
    if (transaction.type == TransactionSpecialType.credit ||
        transaction.type == TransactionSpecialType.debt) {
      transaction = transaction.copyWith(objectiveLoanFk: const Value(null));
    }
    return transaction;
  }

  // create or update a new transaction
  Future<int?>? createOrUpdateTransaction(
    Transaction transaction, {
    bool insert = false,
    bool updateSharedEntry = true,
    Transaction? originalTransaction,
  }) async {
    if (updateSharedEntry == true && appStateSettings["sharedBudgets"] == false) {
      updateSharedEntry = false;
    }
    double maxAmount = 999999999999;
    if (transaction.amount >= maxAmount) {
      transaction = transaction.copyWith(amount: maxAmount);
    } else if (transaction.amount <= -maxAmount)
      transaction = transaction.copyWith(amount: -maxAmount);

    if (transaction.amount == double.infinity ||
        transaction.amount == double.negativeInfinity ||
        transaction.amount.isNaN) {
      return null;
    }

    transaction = transaction.copyWith(
      name: transaction.name.trim(),
      // Don't trim the note since the note can contain links
      // To make a parsed link, user needs to add space afterwards and we want to save this
      //note: transaction.note.trim(),
    );

    if (transaction.type == TransactionSpecialType.credit) {
      transaction = transaction.copyWith(
          income: false, amount: transaction.amount.abs() * -1);
    } else if (transaction.type == TransactionSpecialType.debt) {
      transaction =
          transaction.copyWith(income: true, amount: transaction.amount.abs());
    }

    // Preserve order of balance correction transaction
    // Negative entries at 30 seconds on the minute
    // Positive entries at 31 seconds on the minute
    if (transaction.categoryFk == "0") {
      if (transaction.amount < 0) {
        transaction = transaction.copyWith(
            dateCreated: transaction.dateCreated
                .copyWith(second: 30, millisecond: 0, microsecond: 0));
      } else if (transaction.amount > 0) {
        transaction = transaction.copyWith(
            dateCreated: transaction.dateCreated
                .copyWith(second: 31, millisecond: 0, microsecond: 0));
      }
    }

    // we are saying we still need this category! - for syncing
    try {
      TransactionCategory categoryInUse =
          await getCategoryInstance(transaction.categoryFk);

      // Somehow a subcategory got selected as the main category!
      // Lets swap them - otherwise the wandering transactions algorithm will delete it!
      if (categoryInUse.mainCategoryPk != null) {
        transaction = transaction.copyWith(
          categoryFk: categoryInUse.mainCategoryPk,
          subCategoryFk: Value(transaction.categoryFk),
        );
        categoryInUse = await getCategoryInstance(transaction.categoryFk);
      }

      await createOrUpdateCategory(
        categoryInUse.copyWith(dateTimeModified: Value(DateTime.now())),
        updateSharedEntry: false,
      );
    } catch (e) {
      throw ("category-no-longer-exists");
    }

    // we are saying we still need this subcategory! - for syncing
    if (transaction.subCategoryFk != null) {
      try {
        TransactionCategory subCategoryInUse =
            await getCategoryInstance(transaction.subCategoryFk!);
        await createOrUpdateCategory(
          subCategoryInUse.copyWith(dateTimeModified: Value(DateTime.now())),
          updateSharedEntry: false,
        );
      } catch (e) {
        print("subcategory no longer exists");
        transaction = transaction.copyWith(subCategoryFk: const Value(null));
      }
    }

    // Restrict transaction details when added to long term loan
    transaction = cleanseTransactionForLongTermLoan(transaction);

    // Update the servers entry of the transaction
    if (transaction.paid && updateSharedEntry == true) {
      if (transaction.sharedReferenceBudgetPk != null) {
        Budget budget = await database
            .getBudgetInstance(transaction.sharedReferenceBudgetPk!);
        if (originalTransaction != null) {
          if (originalTransaction.sharedReferenceBudgetPk !=
              transaction.sharedReferenceBudgetPk) {
            await deleteTransaction(transaction.transactionPk);
            return await createOrUpdateTransaction(
              insert: true,
              transaction.copyWith(
                transactionPk: "-1",
                sharedKey: const Value(null),
                // transactionOwnerEmail: Value(null),
                // transactionOriginalOwnerEmail: Value(null),
                sharedDateUpdated: const Value(null),
                sharedStatus: const Value(null),
                // sharedReferenceBudgetPk: Value(null),
              ),
            );
          }
        }

        if (transaction.sharedKey != null && budget.sharedKey != null) {
          sendTransactionSet(transaction, budget);
          transaction =
              transaction.copyWith(sharedStatus: const Value(SharedStatus.waiting));
        } else if (transaction.sharedKey == null && budget.sharedKey != null) {
          sendTransactionAdd(transaction, budget);
          transaction =
              transaction.copyWith(sharedStatus: const Value(SharedStatus.waiting));
        }
      } else {
        if (transaction.sharedStatus == null &&
            originalTransaction != null &&
            originalTransaction.sharedStatus == null) {
        } else {
          try {
            print("REMOVING SHARED");
            await deleteTransaction(transaction.transactionPk);
          } catch (e) {
            print(e.toString());
          }
          return await createOrUpdateTransaction(
              insert: true,
              transaction.copyWith(
                transactionPk: "-1",
                sharedKey: const Value(null),
                transactionOwnerEmail: const Value(null),
                transactionOriginalOwnerEmail: const Value(null),
                sharedDateUpdated: const Value(null),
                sharedStatus: const Value(null),
                sharedReferenceBudgetPk: const Value(null),
              ),
              updateSharedEntry: false);
        }
      }
    }

    transaction = transaction.copyWith(dateTimeModified: Value(DateTime.now()));
    TransactionsCompanion companionToInsert = transaction.toCompanion(true);

    if (insert) {
      // Use auto incremented ID when inserting
      companionToInsert =
          companionToInsert.copyWith(transactionPk: const Value.absent());
    }

    if (insert == false && transaction.methodAdded == MethodAdded.preview) {
      companionToInsert = companionToInsert.copyWith(methodAdded: const Value(null));
    }

    return into(transactions)
        .insert((companionToInsert), mode: InsertMode.insertOrReplace);
  }

  // This doesn't handle shared transactions!
  // updateShared is always false
  // This cannot create new entries, we need a companion for that! (use the function below!)
  // This is good for a migration!
  Future<bool> updateBatchTransactionsOnly(
      List<Transaction> transactionsInserting) async {
    await batch((batch) {
      batch.insertAll(transactions, transactionsInserting,
          mode: InsertMode.insertOrReplace);
    });
    return true;
  }

  Future<bool> createBatchTransactionsOnly(
      List<TransactionsCompanion> transactionsInserting) async {
    await batch((batch) {
      batch.insertAll(transactions, transactionsInserting,
          mode: InsertMode.insert);
    });
    return true;
  }

  Future<List<Transaction>> getAllTransactionsFromCategory(String categoryPk) {
    return (select(transactions)
          ..where((tbl) {
            return tbl.categoryFk.equals(categoryPk);
          })
          ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)]))
        .get();
  }

  Future<List<Transaction>> getAllTransactionsFromSubCategory(
      String categoryPk) {
    return (select(transactions)
          ..where((tbl) {
            return tbl.subCategoryFk.equals(categoryPk);
          })
          ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)]))
        .get();
  }

  Future<List<Transaction>> getAllTransactionsFromWallet(String walletPk) {
    return (select(transactions)
          ..where((tbl) {
            return tbl.walletFk.equals(walletPk) & tbl.paid.equals(true);
          })
          ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)]))
        .get();
  }

  Future<List<Transaction>> getAllTransactionsBelongingToSharedBudget(
      String budgetPk) {
    return (select(transactions)
          ..where((tbl) {
            return tbl.sharedReferenceBudgetPk.equals(budgetPk);
            // & tbl.paid.equals(true);
          })
          ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)]))
        .get();
  }

  Future<List<Transaction>> getAllTransactionsBelongingToExcludedBudget(
      String budgetPk) {
    return (select(transactions)
          ..where((tbl) {
            return tbl.budgetFksExclude.contains(budgetPk);
          }))
        .get();
  }

  Future<List<Transaction>> getAllTransactionsBelongingToObjective(
      String objectivePk) {
    return (select(transactions)
          ..where((tbl) {
            return tbl.objectiveFk.equals(objectivePk) |
                tbl.objectiveLoanFk.equals(objectivePk);
          })
          ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)]))
        .get();
  }

  Future<int> createOrUpdateFromSharedTransaction(Transaction transaction,
      {bool insert = false}) async {
    if (transaction.sharedKey != null) {
      Transaction sharedTransaction;
      try {
        // entry exists, update it
        List<Transaction> sharedTransactions = await (select(transactions)
              ..where((t) =>
                  t.sharedKey.equals(transaction.sharedKey ?? "") |
                  t.sharedOldKey.equals(transaction.sharedKey ?? "")))
            .get();
        if (sharedTransactions.isEmpty) throw ("Need to make a new entry");
        sharedTransaction = sharedTransactions[0];
        sharedTransaction = transaction.copyWith(
            transactionPk: sharedTransaction.transactionPk);
        return await into(transactions).insertOnConflictUpdate(sharedTransaction
            .copyWith(dateTimeModified: Value(DateTime.now())));
      } catch (e) {
        print(e.toString());
        // new entry is needed
        transaction =
            transaction.copyWith(dateTimeModified: Value(DateTime.now()));
        TransactionsCompanion companionToInsert = transaction.toCompanion(true);
        if (insert) {
          // Use auto incremented ID when inserting
          companionToInsert =
              companionToInsert.copyWith(transactionPk: const Value.absent());
        }
        return into(transactions).insert((companionToInsert));
      }
    } else {
      return 0;
    }
  }

  Future<int> deleteFromSharedTransaction(String sharedTransactionKey) async {
    Transaction transactionToDelete = (await (select(transactions)
              ..where((t) => t.sharedKey.equals(sharedTransactionKey)))
            .get())
        .first;
    await createDeleteLog(
        DeleteLogType.Transaction, transactionToDelete.transactionPk);
    return (delete(transactions)
          ..where(
              (t) => t.transactionPk.equals(transactionToDelete.transactionPk)))
        .go();
  }

  Future<List<Transaction>> get allTransactions => select(transactions).get();

  Stream<List<TransactionActivityLog>> watchAllTransactionActivityLog(
      {int? limit}) {
    final $CategoriesTable subCategories = alias(categories, 'subCategories');
    final $ObjectivesTable objectiveLoans = alias(objectives, 'objectiveLoans');

    final query = select(transactions).join([
      innerJoin(
          categories, categories.categoryPk.equalsExp(transactions.categoryFk)),
      leftOuterJoin(
        budgets,
        budgets.budgetPk.equalsExp(transactions.sharedReferenceBudgetPk),
      ),
      leftOuterJoin(
        objectives,
        objectives.objectivePk.equalsExp(transactions.objectiveFk),
      ),
      leftOuterJoin(
        objectiveLoans,
        objectiveLoans.objectivePk.equalsExp(transactions.objectiveLoanFk),
      ),
      leftOuterJoin(subCategories,
          subCategories.categoryPk.equalsExp(transactions.subCategoryFk)),
    ])
      ..limit(limit ?? DEFAULT_LIMIT)
      ..orderBy([OrderingTerm.desc(transactions.dateTimeModified)]);

    return query.watch().map((rows) => rows.map((row) {
          return TransactionActivityLog(
            dateTime:
                row.readTable(transactions).dateTimeModified ?? DateTime.now(),
            transaction: row.readTable(transactions),
            transactionWithCategory: TransactionWithCategory(
              category: row.readTable(categories),
              transaction: row.readTable(transactions),
              budget: row.readTableOrNull(budgets),
              objective: row.readTableOrNull(objectives),
              subCategory: row.readTableOrNull(subCategories),
              objectiveLoan: row.readTableOrNull(objectiveLoans),
            ),
          );
        }).toList());
  }

  Stream<List<TransactionActivityLog>> watchAllTransactionDeleteActivityLog(
      {int? limit}) {
    final query = select(deleteLogs)
      ..where((l) => l.type.equals(DeleteLogType.Transaction.index))
      ..limit(limit ?? DEFAULT_LIMIT)
      ..orderBy([(t) => OrderingTerm.desc(deleteLogs.dateTimeModified)]);

    return query.watch().map((rows) => rows.map((DeleteLog row) {
          Transaction? transaction =
              getTransactionFromRecentlyDeleted(row.entryPk);
          return TransactionActivityLog(
            dateTime: row.dateTimeModified,
            deleteLog: row,
            transaction: transaction,
          );
        }).toList());
  }

  Future<List<Budget>> getAllBudgetsAddedTransactionsOnly() {
    return (select(budgets)
          ..where((b) =>
              (b.addedTransactionsOnly.equals(true) & b.sharedKey.isNull()))
          ..orderBy([(c) => OrderingTerm.asc(c.order)]))
        .get();
  }

  //delete transaction given key
  Future deleteTransaction(String transactionPk,
      {bool updateSharedEntry = true}) async {
    if (updateSharedEntry == true && appStateSettings["sharedBudgets"] == false) {
      updateSharedEntry = false;
    }
    // Send the delete log to the server
    if (updateSharedEntry) {
      Transaction transactionToDelete =
          await database.getTransactionFromPk(transactionPk);
      if (transactionToDelete.sharedKey != null &&
          transactionToDelete.sharedReferenceBudgetPk != null) {
        Budget budget = await database
            .getBudgetInstance(transactionToDelete.sharedReferenceBudgetPk!);
        sendTransactionDelete(transactionToDelete, budget);
      }
    }
    await createDeleteLog(DeleteLogType.Transaction, transactionPk);
    return (delete(transactions)
          ..where((t) => t.transactionPk.equals(transactionPk)))
        .go();
  }

  Future deleteTransactions(List<String> transactionPks,
      {bool updateSharedEntry = true}) async {
    if (updateSharedEntry == true && appStateSettings["sharedBudgets"] == false) {
      updateSharedEntry = false;
    }
    // Send the delete log to the server
    for (String transactionPk in transactionPks) {
      if (updateSharedEntry) {
        Transaction transactionToDelete =
            await database.getTransactionFromPk(transactionPk);
        if (transactionToDelete.sharedKey != null &&
            transactionToDelete.sharedReferenceBudgetPk != null) {
          Budget budget = await database
              .getBudgetInstance(transactionToDelete.sharedReferenceBudgetPk!);
          sendTransactionDelete(transactionToDelete, budget);
        }
      }
    }

    await createDeleteLogs(DeleteLogType.Transaction, transactionPks);
    return (delete(transactions)
          ..where((t) => t.transactionPk.isIn(transactionPks)))
        .go();
  }

  Future unAssignSubCategoryFromTransactions(String categoryPk) async {
    List<Transaction> transactionsWithSubCategory =
        await getAllTransactionsFromSubCategory(categoryPk);
    List<Transaction> transactionsInserting = [];
    for (Transaction transaction in transactionsWithSubCategory) {
      transactionsInserting.add(transaction.copyWith(
          subCategoryFk: const Value(null), dateTimeModified: Value(DateTime.now())));
    }
    await updateBatchTransactionsOnly(transactionsInserting);
  }

  Future changeTransactionsTitle(
      List<Transaction> transactionsToUpdate, String title) async {
    List<Transaction> transactionsInserting = [];
    for (Transaction transaction in transactionsToUpdate) {
      transactionsInserting.add(transaction.copyWith(
          name: title, dateTimeModified: Value(DateTime.now())));
    }
    await updateBatchTransactionsOnly(transactionsInserting);
  }

  Future<List<Transaction>> getAllTransactionsSharedInCategory(categoryFk) {
    return (select(transactions)
          ..where((tbl) {
            return tbl.sharedKey.isNotNull() &
                tbl.categoryFk.equals(categoryFk);
          }))
        .get();
  }

  //delete transactions that belong to specific category key
  Future deleteCategoryTransactions(String categoryPk) async {
    List<Transaction> transactionsToDelete = await (select(transactions)
          ..where((t) => t.categoryFk.equals(categoryPk)))
        .get();
    List<String> transactionPks = transactionsToDelete
        .map((transaction) => transaction.transactionPk)
        .toList();
    await createDeleteLogs(DeleteLogType.Transaction, transactionPks);
    return (delete(transactions)..where((t) => t.categoryFk.equals(categoryPk)))
        .go();
  }

  Future<bool> moveWalletTransactions(
    AllWallets allWallets,
    String? walletPk,
    String toWalletPk, {
    List<Transaction>? transactionsToMove,
  }) async {
    List<Transaction> transactionsForMove = transactionsToMove ??
        (await (select(transactions)
              ..where((tbl) {
                return tbl.walletFk.equals(walletPk!);
              }))
            .get());
    List<Transaction> allTransactionsToUpdate = [];
    for (Transaction transaction in transactionsForMove) {
      allTransactionsToUpdate.add(transaction.copyWith(
        amount: (amountRatioFromToCurrency(
                    allWallets.indexedByPk[transaction.walletFk]?.currency ??
                        "usd",
                    allWallets.indexedByPk[toWalletPk]?.currency ?? "usd") ??
                1) *
            transaction.amount,
        dateTimeModified: Value(DateTime.now()),
        walletFk: toWalletPk,
      ));
    }
    await updateBatchTransactionsOnly(allTransactionsToUpdate);
    return true;
  }

  Future<bool> transferTransactionsOnly(
      String walletPk, String toWalletPk) async {
    List<Transaction> transactionsForMove = (await (select(transactions)
          ..where((tbl) {
            return tbl.walletFk.equals(walletPk);
          }))
        .get());
    List<Transaction> allTransactionsToUpdate = [];
    for (Transaction transaction in transactionsForMove) {
      allTransactionsToUpdate.add(transaction.copyWith(
        dateTimeModified: Value(DateTime.now()),
        walletFk: toWalletPk,
      ));
    }
    await updateBatchTransactionsOnly(allTransactionsToUpdate);
    return true;
  }

  Future updateDateTimeCreatedOfTransactions(
      List<Transaction> transactionsToUpdate, DateTime dateCreated) async {
    List<Transaction> allTransactionsToUpdate = [];
    int secondOffset = 0;
    // Apply second offset so transactions don't switch when they are edited and have exact same date
    for (Transaction transaction in transactionsToUpdate) {
      allTransactionsToUpdate.add(transaction.copyWith(
        dateCreated: dateCreated.add(Duration(seconds: secondOffset)),
        dateTimeModified: Value(DateTime.now()),
      ));
      secondOffset++;
    }
    await updateBatchTransactionsOnly(allTransactionsToUpdate);
  }

  // Returns the number of updates transactions
  Future<int> moveTransactionsToBudget(
      List<Transaction> transactionsToMove, String? addedBudgetPk) async {
    List<Transaction> allTransactionsToUpdate = [];
    for (Transaction transaction in transactionsToMove) {
      // if (addedBudgetPk == null ||
      //     canAddToBudget(transaction.income, transaction.type)) {
      allTransactionsToUpdate.add(transaction.copyWith(
        sharedReferenceBudgetPk: Value(addedBudgetPk),
        dateTimeModified: Value(DateTime.now()),
      ));
    }
    await updateBatchTransactionsOnly(allTransactionsToUpdate);
    return allTransactionsToUpdate.length;
  }

  // Returns the number of updates transactions
  Future<int> clearExcludeTransactions(List<Transaction> transactionsToMove,
      String? excludedBudgetPkToClear) async {
    List<Transaction> allTransactionsToUpdate = [];
    for (Transaction transaction in transactionsToMove) {
      List<String> budgetFksExclude = transaction.budgetFksExclude ?? [];
      budgetFksExclude.remove(excludedBudgetPkToClear);
      allTransactionsToUpdate.add(transaction.copyWith(
        budgetFksExclude:
            Value(budgetFksExclude.isEmpty ? null : budgetFksExclude),
        dateTimeModified: Value(DateTime.now()),
      ));
    }
    await updateBatchTransactionsOnly(allTransactionsToUpdate);
    return allTransactionsToUpdate.length;
  }

  Future<int> moveTransactionsToObjective(List<Transaction> transactionsToMove,
      String? objectivePk, ObjectiveType objectiveType) async {
    List<Transaction> allTransactionsToUpdate = [];
    for (Transaction transaction in transactionsToMove) {
      if (objectiveType == ObjectiveType.goal) {
        if (objectivePk == null) {
          transaction = transaction.copyWith(
            objectiveFk: const Value(null),
          );
        } else {
          transaction = transaction.copyWith(
            objectiveFk: Value(objectivePk),
            objectiveLoanFk: const Value(null),
          );
        }
      } else if (objectiveType == ObjectiveType.loan) {
        if (objectivePk == null) {
          transaction = transaction.copyWith(
            objectiveLoanFk: const Value(null),
          );
        } else {
          transaction = transaction.copyWith(
            objectiveFk: const Value(null),
            objectiveLoanFk: Value(objectivePk),
          );
        }
      }

      transaction = cleanseTransactionForLongTermLoan(transaction);

      transaction = transaction.copyWith(
        dateTimeModified: Value(DateTime.now()),
      );

      allTransactionsToUpdate.add(transaction);
    }
    await updateBatchTransactionsOnly(allTransactionsToUpdate);
    return allTransactionsToUpdate.length;
  }

  Future moveTransactionsToCategory(List<Transaction> transactionsToMove,
      String categoryPk, String? subCategoryPk, bool clearSubcategory) async {
    List<Transaction> allTransactionsToUpdate = [];
    if (clearSubcategory == false && subCategoryPk == null) {
      List<String> subCategories =
          (await database.getAllSubCategoriesOfMainCategory(categoryPk))
              .map((c) => c.categoryPk)
              .toList();
      for (Transaction transaction in transactionsToMove) {
        bool clearSubCategory = true;
        if (subCategories.contains(transaction.subCategoryFk)) {
          clearSubCategory = false;
        }
        allTransactionsToUpdate.add(transaction.copyWith(
          categoryFk: categoryPk,
          dateTimeModified: Value(DateTime.now()),
          subCategoryFk: Value(
              clearSubCategory == true ? null : transaction.subCategoryFk),
        ));
      }
    } else {
      for (Transaction transaction in transactionsToMove) {
        allTransactionsToUpdate.add(transaction.copyWith(
          categoryFk: categoryPk,
          dateTimeModified: Value(DateTime.now()),
          subCategoryFk: Value(subCategoryPk),
        ));
      }
    }

    return await updateBatchTransactionsOnly(allTransactionsToUpdate);
  }

  //delete transactions that belong to specific wallet key
  Future deleteWalletsTransactions(String walletPk) async {
    List<Transaction> transactionPkForDelete = await (select(transactions)
          ..where((tbl) {
            return tbl.walletFk.equals(walletPk);
          }))
        .get();
    List<String> transactionPks =
        transactionPkForDelete.map((t) => t.transactionPk).toList();
    await createDeleteLogs(DeleteLogType.Transaction, transactionPks);
    return (delete(transactions)..where((t) => t.walletFk.equals(walletPk)))
        .go();
  }

  Stream<double?> totalDoubleStream(List<Stream<double?>> mergedStreams) {
    return StreamZip(mergedStreams)
        .map((list) => list.where((x) => x != null))
        .map((list) => list.reduce((acc, val) => (acc ?? 0) + (val ?? 0)));
  }

  Stream<double?> watchTotalSpentGivenList(
      AllWallets allWallets, List<String> transactionPks) {
    List<Stream<double?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt = transactions.amount.sum();
      JoinedSelectStatement<$TransactionsTable, Transaction> query;

      query = (selectOnly(transactions)
        ..addColumns([totalAmt])
        ..where(
          transactions.transactionPk.isIn(transactionPks) &
              transactions.walletFk.equals(wallet.walletPk),
        ));
      mergedStreams.add(query
          .map(((row) =>
              (row.read(totalAmt) ?? 0) *
              (amountRatioToPrimaryCurrency(allWallets, wallet.currency))))
          .watchSingle());
    }

    return totalDoubleStream(mergedStreams);
  }

  Expression<bool> onlyShowIfFollowsSearchFilters(
    $TransactionsTable tbl,
    SearchFilters? searchFilters, {
    required $CategoriesTable? joinedWithSubcategoriesTable,
    required $ObjectivesTable? joinedWithObjectiveLoans,
    required bool joinedWithCategories,
    required bool joinedWithBudgets,
    required bool joinedWithObjectives,
  }) {
    if (searchFilters == null) return const Constant(true);

    Expression<bool> isInWalletPks =
        onlyShowBasedOnWalletFks(tbl, searchFilters.walletPks);
    Expression<bool> isInCategoryPks =
        onlyShowBasedOnCategoryFks(tbl, searchFilters.categoryPks, null);
    Expression<bool> isInSubcategoryPks =
        onlyShowBasedOnSubcategoryFks(tbl, searchFilters.subcategoryPks);
    Expression<bool> isInBudgetPks =
        onlyShowBasedOnBudgetFks(tbl, searchFilters.budgetPks);
    Expression<bool> isInExcludedBudgetPks =
        onlyShowBasedOnExcludedBudgetFks(tbl, searchFilters.excludedBudgetPks);
    Expression<bool> isInObjectivePks =
        onlyShowBasedOnObjectiveFks(tbl, searchFilters.objectivePks);
    Expression<bool> isInObjectiveLoanPks =
        onlyShowBasedOnObjectiveLoanFks(tbl, searchFilters.objectiveLoanPks);

    Expression<bool> isBalanceCorrectionAnd =
        searchFilters.categoryPks.contains("0")
            ? const Constant(true)
            : tbl.categoryFk.equals("0").not();
    Expression<bool> isNotLoan = tbl.objectiveLoanFk.isNull() &
        tbl.type.isNotInValues(
            [TransactionSpecialType.credit, TransactionSpecialType.debt]);
    Expression<bool> isIncome = searchFilters.expenseIncome.isEmpty
        ? const Constant(true)
        : searchFilters.expenseIncome.contains(ExpenseIncome.income)
            ? tbl.income.equals(true) & isBalanceCorrectionAnd & isNotLoan
            : const Constant(false);
    Expression<bool> isExpense = searchFilters.expenseIncome.isEmpty
        ? const Constant(true)
        : searchFilters.expenseIncome.contains(ExpenseIncome.expense)
            ? tbl.income.equals(false) & isBalanceCorrectionAnd & isNotLoan
            : const Constant(false);
    Expression<bool> isPositiveCashFlow =
        searchFilters.positiveCashFlow == true ||
                searchFilters.positiveCashFlow == false
            ? tbl.income.equals(searchFilters.positiveCashFlow == true)
            : const Constant(true);

    Expression<bool> isPaid = searchFilters.paidStatus.isEmpty
        ? const Constant(true)
        : searchFilters.paidStatus.contains(PaidStatus.paid)
            ? tbl.paid.equals(true) &
                tbl.type.isNotNull() &
                tbl.type.isNotInValues([
                  TransactionSpecialType.debt,
                  TransactionSpecialType.credit
                ])
            : const Constant(false);
    Expression<bool> isNotPaid = searchFilters.paidStatus.isEmpty
        ? const Constant(true)
        : searchFilters.paidStatus.contains(PaidStatus.notPaid)
            ? tbl.paid.equals(false) &
                tbl.type.isNotNull() &
                tbl.type.isNotInValues([
                  TransactionSpecialType.debt,
                  TransactionSpecialType.credit
                ])
            : const Constant(false);
    Expression<bool> isSkippedPaid = searchFilters.paidStatus.isEmpty
        ? const Constant(true)
        : searchFilters.paidStatus.contains(PaidStatus.skipped)
            ? tbl.skipPaid.equals(true) & tbl.type.isNotNull()
            : const Constant(false);

    Expression<bool> isLongTermLoanBorrowed = const Constant(false);
    Expression<bool> isLongTermLoanLent = const Constant(false);
    if (searchFilters.transactionTypes
        .contains(TransactionSpecialType.credit)) {
      if (joinedWithObjectiveLoans != null) {
        isLongTermLoanLent =
            tbl.objectiveLoanFk.isNotNull() & joinedWithObjectiveLoans.income;
      } else {
        isLongTermLoanLent = tbl.objectiveLoanFk.isNotNull() & tbl.income.not();
      }
    }
    if (searchFilters.transactionTypes.contains(TransactionSpecialType.debt)) {
      if (joinedWithObjectiveLoans != null) {
        isLongTermLoanBorrowed = tbl.objectiveLoanFk.isNotNull() &
            joinedWithObjectiveLoans.income.not();
      } else {
        isLongTermLoanBorrowed = tbl.objectiveLoanFk.isNotNull() & tbl.income;
      }
    }
    Expression<bool> isTransactionType =
        searchFilters.transactionTypes.isNotEmpty
            ? tbl.type.isInValues(searchFilters.transactionTypes) |
                isLongTermLoanLent |
                isLongTermLoanBorrowed
            : const Constant(true);

    Expression<bool> includeShared =
        searchFilters.budgetTransactionFilters.isEmpty
            ? const Constant(true)
            : searchFilters.budgetTransactionFilters.contains(
                        BudgetTransactionFilters.sharedToOtherBudget) ==
                    true
                ? tbl.sharedKey.isNotNull()
                : const Constant(false);

    Expression<bool> includeAdded = searchFilters
                .budgetTransactionFilters.isEmpty
        ? const Constant(true)
        : searchFilters.budgetTransactionFilters
                    .contains(BudgetTransactionFilters.addedToOtherBudget) ==
                true
            ? tbl.sharedReferenceBudgetPk.isNotNull() & tbl.sharedKey.isNull()
            : const Constant(false);

    Expression<bool> isMethodAdded =
        onlyShowBasedOnMethodAdded(tbl, searchFilters.methodAdded);

    Expression<bool> isInAmountRange = searchFilters.amountRange != null
        ? tbl.amount
                .isBiggerOrEqualValue(searchFilters.amountRange?.start ?? 0) &
            tbl.amount
                .isSmallerOrEqualValue(searchFilters.amountRange?.end ?? 0)
        : const Constant(true);

    Expression<bool> isInDateTimeRange = onlyShowBasedOnTimeRange(
        tbl,
        searchFilters.dateTimeRange?.start,
        searchFilters.dateTimeRange?.end,
        null);

    String searchQuery = searchFilters.searchQuery ?? "";
    Expression<bool> isInQuery = onlyShowTransactionBasedOnSearchQuery(
      tbl,
      searchQuery,
      withCategories: joinedWithCategories,
      joinedWithSubcategoriesTable: joinedWithSubcategoriesTable,
      joinedWithObjectiveLoans: joinedWithObjectiveLoans,
      withBudgets: joinedWithBudgets,
      withObjectives: joinedWithObjectives,
    );

    Expression<bool> isInTitleContains =
        searchFilters.titleContains == null || searchFilters.titleContains == ""
            ? const Constant(true)
            : const Constant(false);

    if (searchFilters.titleContains != null) {
      String stringToSplit = searchFilters.titleContains ?? "";
      if (stringToSplit.endsWith(",")) {
        stringToSplit = stringToSplit.substring(0, stringToSplit.length - 1);
      }
      for (String titleContain in stringToSplit.split(", ")) {
        isInTitleContains |=
            tbl.name.collate(Collate.noCase).like("%$titleContain%");
      }
    }

    String? noteContains = searchFilters.noteContains;
    Expression<bool> isInNoteContains = noteContains == null
        ? const Constant(true)
        : tbl.note.collate(Collate.noCase).like("%$noteContains%");

    return isInWalletPks &
        isInCategoryPks &
        isInSubcategoryPks &
        isInBudgetPks &
        isInExcludedBudgetPks &
        isInObjectivePks &
        isInObjectiveLoanPks &
        isInQuery &
        (isIncome | isExpense) &
        isPositiveCashFlow &
        (isPaid | isNotPaid | isSkippedPaid) &
        isInDateTimeRange &
        isTransactionType &
        (includeShared | includeAdded) &
        isInAmountRange &
        isMethodAdded &
        isInTitleContains &
        isInNoteContains;
  }

  Expression<bool> onlyShowTransactionBasedOnSearchQuery(
    $TransactionsTable tbl,
    String? searchQuery, {
    required bool withCategories,
    required $CategoriesTable? joinedWithSubcategoriesTable,
    required $ObjectivesTable? joinedWithObjectiveLoans,
    bool? withBudgets,
    bool? withObjectives,
  }) {
    // If withCategories if true, you will need to use a join with categories!
    return searchQuery == "" || searchQuery == null
        ? const Constant(true)
        : (withCategories == true
                ? categories.name
                    .collate(Collate.noCase)
                    .like("%$searchQuery%")
                : const Constant(false)) |
            (joinedWithSubcategoriesTable != null
                ? joinedWithSubcategoriesTable.name
                    .collate(Collate.noCase)
                    .like("%$searchQuery%")
                : const Constant(false)) |
            (withBudgets == true
                ? budgets.name
                    .collate(Collate.noCase)
                    .like("%$searchQuery%")
                : const Constant(false)) |
            (withObjectives == true
                ? objectives.name
                    .collate(Collate.noCase)
                    .like("%$searchQuery%")
                : const Constant(false)) |
            (joinedWithObjectiveLoans != null
                ? joinedWithObjectiveLoans.name
                    .collate(Collate.noCase)
                    .like("%$searchQuery%")
                : const Constant(false)) |
            tbl.name.collate(Collate.noCase).like("%$searchQuery%") |
            tbl.note.collate(Collate.noCase).like("%$searchQuery%") |
            onlyShowIfSearchQueryDateIsDate(searchQuery, tbl) |
            onlyShowIfSearchQueryAmount(searchQuery, tbl.amount);
  }

  Expression<bool> onlyShowIfSearchQueryAmount(
      String searchQuery, GeneratedColumn<num> amount) {
    (double, double)? bounds = parseSearchQueryForAmountText(searchQuery);
    if (bounds == null) return const Constant(false);
    double lowerBound = bounds.$1;
    double upperBound = bounds.$2;

    final Expression<bool> condition =
        (amount.isBiggerOrEqualValue(lowerBound.abs()) &
                amount.isSmallerThanValue(upperBound.abs())) |
            (amount.isSmallerOrEqualValue(-lowerBound.abs()) &
                amount.isBiggerThanValue(-upperBound.abs()));

    return condition;
  }

  Expression<bool> onlyShowIfSearchQueryDateIsDate(
      String searchQuery, $TransactionsTable tbl) {
    return Expression.or([
      for (DateTimeRange dateTimeRange
          in createDateTimeRanges(parseSearchQueryForDateTimeText(searchQuery)))
        onlyShowBasedOnTimeRange(
            tbl, dateTimeRange.start, dateTimeRange.end, null)
    ]);
  }

  Expression<bool> onlyShowIfFollowsFilters(
    $TransactionsTable tbl, {
    required Budget? budget,
    required List<BudgetTransactionFilters>? budgetTransactionFilters,
    required List<String>? memberTransactionFilters,
  }) {
    Expression<bool> memberIncluded = memberTransactionFilters == null
        ? const Constant(true)
        : (tbl.sharedKey.isNotNull() &
                tbl.transactionOwnerEmail.isIn(memberTransactionFilters) |
            tbl.sharedKey.isNull());

    Expression<bool> includeShared = budgetTransactionFilters
                ?.contains(BudgetTransactionFilters.sharedToOtherBudget) ==
            false
        ? Constant(
              isFilterSelectedWithDefaults(budgetTransactionFilters,
                  BudgetTransactionFilters.sharedToOtherBudget),
            ) |
            (tbl.sharedKey.isNull())
        : const Constant(true);

    Expression<bool> includeAdded = budgetTransactionFilters
                ?.contains(BudgetTransactionFilters.addedToOtherBudget) ==
            false
        ? Constant(
              isFilterSelectedWithDefaults(budgetTransactionFilters,
                  BudgetTransactionFilters.addedToOtherBudget),
            ) |
            (tbl.sharedReferenceBudgetPk.isNull() | tbl.sharedKey.isNotNull())
        : const Constant(true);

    Expression<bool> includeIncome = budgetTransactionFilters
                ?.contains(BudgetTransactionFilters.includeIncome) ==
            false
        ? Constant(
              isFilterSelectedWithDefaults(budgetTransactionFilters,
                  BudgetTransactionFilters.includeIncome),
            ) |
            (budget?.income == true
                ? (tbl.income.equals(true))
                : (tbl.income.equals(false)))
        : const Constant(true);

    Expression<bool> includeDebtAndCredit = budgetTransactionFilters
                ?.contains(BudgetTransactionFilters.includeDebtAndCredit) ==
            false
        ? Constant(
              isFilterSelectedWithDefaults(budgetTransactionFilters,
                  BudgetTransactionFilters.includeDebtAndCredit),
            ) |
            (((tbl.type.isNotIn([
                      TransactionSpecialType.credit.index,
                      TransactionSpecialType.debt.index
                    ]) |
                    tbl.type.isNull()) &
                (tbl.objectiveLoanFk.isNull())))
        : const Constant(true);

    Expression<bool> includeAddedToObjective = budgetTransactionFilters
                ?.contains(BudgetTransactionFilters.addedToObjective) ==
            false
        ? Constant(
              isFilterSelectedWithDefaults(budgetTransactionFilters,
                  BudgetTransactionFilters.addedToObjective),
            ) |
            (tbl.objectiveFk.isNull())
        : const Constant(true);

    Expression<bool> includeBalanceCorrection = budgetTransactionFilters
                ?.contains(BudgetTransactionFilters.includeBalanceCorrection) ==
            false
        ? Constant(
              isFilterSelectedWithDefaults(budgetTransactionFilters,
                  BudgetTransactionFilters.includeBalanceCorrection),
            ) |
            (tbl.categoryFk.equals("0").not())
        : const Constant(true);

    return memberIncluded &
        includeShared &
        includeAdded &
        includeIncome &
        includeDebtAndCredit &
        includeAddedToObjective &
        includeBalanceCorrection;
  }

  Stream<double?> watchTotalSpentByCurrentUserOnly(
    AllWallets allWallets,
    DateTime start,
    DateTime end,
    String budgetPk,
  ) {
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
                //transactions.income.equals(false) &
                transactions.walletFk.equals(wallet.walletPk) &
                    onlyShowBasedOnTimeRange(
                        transactions, startDate, endDate, null) &
                    onlyShowIfFollowsFilters(
                      transactions,
                      budget: null,
                      budgetTransactionFilters: null,
                      memberTransactionFilters: [
                        appStateSettings["currentUserEmail"] ?? ""
                      ],
                    ) &
                    transactions.sharedReferenceBudgetPk.equals(budgetPk)));
      mergedStreams.add(query
          .map(((row) =>
              (row.read(totalAmt) ?? 0) *
              (amountRatioToPrimaryCurrency(allWallets, wallet.currency))))
          .watchSingleOrNull());
    }

    return totalDoubleStream(mergedStreams);
  }

  Stream<double?> watchTotalSpentByUser(
      AllWallets allWallets,
      DateTime start,
      DateTime end,
      List<String>? categoryFks,
      List<String>? categoryFksExclude,
      String userEmail,
      String onlyShowTransactionsBelongingToBudgetPk,
      {bool allTime = false}) {
    DateTime startDate = start.justDay();
    DateTime endDate = end.justDay();
    List<Stream<double?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt =
          transactions.amount.sum(filter: transactions.paid.equals(true));
      JoinedSelectStatement<$TransactionsTable, Transaction> query;

      query = (selectOnly(transactions)
        ..addColumns([totalAmt])
        ..where((allTime
                ? transactions.dateCreated.isNotNull()
                : transactions.dateCreated
                    .isBetweenValues(startDate, endDate)) &
            //transactions.income.equals(false) &
            transactions.walletFk.equals(wallet.walletPk) &
            isInCategory(transactions, categoryFks, categoryFksExclude) &
            transactions.transactionOwnerEmail.equals(userEmail) &
            transactions.sharedReferenceBudgetPk
                .equals(onlyShowTransactionsBelongingToBudgetPk)));
      mergedStreams.add(query
          .map(((row) =>
              (row.read(totalAmt) ?? 0) *
              (amountRatioToPrimaryCurrency(allWallets, wallet.currency))))
          .watchSingleOrNull());
    }
    return totalDoubleStream(mergedStreams);
  }

  Stream<List<Transaction>> watchAllTransactionsByUser(
      {int? limit,
      required DateTime start,
      required DateTime end,
      required List<String>? categoryFks,
      required List<String>? categoryFksExclude,
      required String userEmail}) {
    DateTime startDate = start.justDay();
    DateTime endDate = end.justDay();
    return (select(transactions)
          ..where((tbl) {
            return tbl.dateCreated.isBetweenValues(startDate, endDate) &
                tbl.paid.equals(true) &
                tbl.income.equals(false) &
                isInCategory(tbl, categoryFks, categoryFksExclude) &
                tbl.transactionOwnerEmail.equals(userEmail);
          })
          ..orderBy([(b) => OrderingTerm.desc(b.dateCreated)])
          ..limit(limit ?? DEFAULT_LIMIT))
        .watch();
  }

  Expression<bool> onlyShowIfMember($TransactionsTable tbl, String? member) {
    return (member != null
        ? tbl.transactionOwnerEmail.equals(member)
        : const Constant(true));
  }

  Expression<bool> onlyShowBasedOnIncome($TransactionsTable tbl, bool? income) {
    return (income != null ? tbl.income.equals(income) : const Constant(true));
  }

  // Balance correction category has pk "0"
  // We also want to include these transactions if isIncome is null (total net spending)
  Expression<bool> onlyShowIfNotBalanceCorrection(
      $TransactionsTable tbl, bool? isIncome) {
    return ((tbl.categoryFk.equals("0").not()) |
        (isIncome == null ? const Constant(true) : const Constant(false)));
  }

  // If followCustomPeriodCycle is true, cycleSettingsExtension should always be passed in a value!
  Expression<bool> onlyShowIfFollowCustomPeriodCycle(
    $TransactionsTable tbl,
    bool followCustomPeriodCycle, {
    String cycleSettingsExtension = "",
    DateTimeRange? forcedDateTimeRange,
  }) {
    if (forcedDateTimeRange != null) {
      return onlyShowBasedOnTimeRange(
          tbl, forcedDateTimeRange.start, forcedDateTimeRange.end, null,
          allTime: false);
    }
    CycleType selectedPeriodType = CycleType.values[
        appStateSettings["selectedPeriodCycleType$cycleSettingsExtension"] ??
            0];
    if (followCustomPeriodCycle == false) {
      return const Constant(true);
    } else if (selectedPeriodType == CycleType.allTime) {
      return const Constant(true);
    } else if (selectedPeriodType == CycleType.cycle) {
      DateTimeRange budgetRange = getCycleDateTimeRange(cycleSettingsExtension);
      DateTime startDate = budgetRange.start.justDay();
      DateTime endDate = budgetRange.end.justDay();
      return onlyShowBasedOnTimeRange(tbl, startDate, endDate, null,
          allTime: false);
    } else if (selectedPeriodType == CycleType.pastDays) {
      DateTime startDate =
          getStartDateOfSelectedCustomPeriod(cycleSettingsExtension) ??
              DateTime.now();
      DateTime? endDate =
          getEndDateOfSelectedCustomPeriod(cycleSettingsExtension);
      return onlyShowBasedOnTimeRange(tbl, startDate, endDate, null);
    } else if (selectedPeriodType == CycleType.dateRange) {
      DateTime startDate =
          getStartDateOfSelectedCustomPeriod(cycleSettingsExtension) ??
              DateTime.now();
      DateTime? endDate =
          getEndDateOfSelectedCustomPeriod(cycleSettingsExtension);
      if (endDate != null) {
        return onlyShowBasedOnTimeRange(tbl, startDate, endDate, null,
            allTime: false);
      } else {
        return tbl.dateCreated.isBiggerOrEqualValue(startDate);
      }
    }
    return const Constant(true);
  }

  Expression<bool> onlyShowBasedOnMethodAdded(
      $TransactionsTable tbl, List<MethodAdded?>? methodAdded) {
    return (methodAdded != null && methodAdded.isNotEmpty
        ? tbl.methodAdded.isInValues(methodAdded)
        : const Constant(true));
  }

  // Start date is in the past
  // End date is in the future
  // Start -> End
  Expression<bool> onlyShowBasedOnTimeRange($TransactionsTable tbl,
      DateTime? startDate, DateTime? endDate, Budget? budget,
      {bool? allTime = false}) {
    return (budget != null &&
            // Only if an Added only, Custom budget -> show all transactions belonging to it, even if outside the date range
            (budget.addedTransactionsOnly == true &&
                budget.sharedKey == null &&
                budget.reoccurrence == BudgetReoccurence.custom)
        ? const Constant(true)
        : (allTime == true || (startDate == null && endDate == null)
            ? const Constant(true)
            : startDate == null && endDate != null
                ? isOnDay(transactions.dateCreated, endDate) |
                    transactions.dateCreated.isSmallerOrEqualValue(endDate)
                : startDate != null && endDate == null
                    ? isOnDay(transactions.dateCreated, startDate) |
                        transactions.dateCreated.isBiggerOrEqualValue(startDate)
                    : isOnDay(transactions.dateCreated, endDate!) |
                        isOnDay(transactions.dateCreated, startDate!) |
                        transactions.dateCreated
                            .isBetweenValues(startDate, endDate)));
  }

  // Remove balance correction and
  // remove loans transactions here - we don't want loans to contribute to our other totals, only net
  Expression<bool> onlyShowIfOnlyExpenseAndIncome(
      $TransactionsTable tbl, bool enabled) {
    return (enabled == false ? const Constant(true) : const Constant(false)) |
        ((tbl.objectiveLoanFk.isNull() &
            tbl.type.isNotInValues(
                [TransactionSpecialType.credit, TransactionSpecialType.debt]) &
            tbl.categoryFk.equals("0").not()));
  }

  Stream<TotalWithCount?> watchTotalWithCountOfUpcomingOverdue({
    required AllWallets allWallets,
    required bool? isOverdueTransactions,
    String? searchString,
    bool followCustomPeriodCycle = false,
    String cycleSettingsExtension = "",
    SearchFilters? searchFilters,
    DateTimeRange? forcedDateTimeRange,
  }) {
    List<Stream<TotalWithCount?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt = transactions.amount.sum();
      final totalCount = transactions.transactionPk.count();
      final $CategoriesTable subCategories = alias(categories, 'subCategories');
      final query = selectOnly(transactions)
        ..addColumns([totalAmt, totalCount])
        ..join([
          innerJoin(categories,
              categories.categoryPk.equalsExp(transactions.categoryFk)),
          leftOuterJoin(subCategories,
              subCategories.categoryPk.equalsExp(transactions.subCategoryFk)),
        ])
        ..where(onlyShowIfFollowsSearchFilters(
              transactions,
              searchFilters,
              joinedWithSubcategoriesTable: null,
              joinedWithCategories: false,
              joinedWithBudgets: false,
              joinedWithObjectives: false,
              joinedWithObjectiveLoans: null,
            ) &
            onlyShowIfFollowCustomPeriodCycle(
              transactions,
              followCustomPeriodCycle,
              cycleSettingsExtension: cycleSettingsExtension,
              forcedDateTimeRange: forcedDateTimeRange,
            ) &
            onlyShowTransactionBasedOnSearchQuery(
              transactions,
              searchString,
              withCategories: true,
              joinedWithSubcategoriesTable: subCategories,
              joinedWithObjectiveLoans: null,
            ) &
            // transactions.income.equals(false) &
            transactions.paid.equals(false) &
            transactions.skipPaid.equals(false) &
            transactions.walletFk.equals(wallet.walletPk) &
            (isOverdueTransactions == null
                ? const Constant(true)
                : isOverdueTransactions == true
                    ? transactions.dateCreated
                        .isSmallerThanValue(DateTime.now())
                    : transactions.dateCreated
                        .isBiggerThanValue(DateTime.now())) &
            (transactions.type
                    .equals(TransactionSpecialType.subscription.index) |
                transactions.type
                    .equals(TransactionSpecialType.repetitive.index) |
                transactions.type
                    .equals(TransactionSpecialType.upcoming.index)));
      mergedStreams.add(query
          .map((row) => TotalWithCount(
              total: (row.read(totalAmt) ?? 0) *
                  (amountRatioToPrimaryCurrency(allWallets, wallet.currency)),
              count: row.read(totalCount) ?? 0))
          .watchSingle());
    }
    return totalTotalWithCountStream(mergedStreams);
  }

  Stream<TotalWithCount?> totalTotalWithCountStream(
      List<Stream<TotalWithCount?>> mergedStreams) {
    return StreamZip(mergedStreams)
        .map((list) => list.where((x) => x != null))
        .map((list) => list.reduce((acc, val) => TotalWithCount(
            total: (acc?.total ?? 0) + (val?.total ?? 0),
            count: (acc?.count ?? 0) + (val?.count ?? 0))));
  }

  // Related query: watchTotalWithCountOfCreditDebtLongTermLoansOffset
  Stream<TotalWithCount?> watchTotalWithCountOfCreditDebt({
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
      final totalAmt = transactions.amount.sum();
      final totalCount = transactions.transactionPk.count();
      final $CategoriesTable subCategories = alias(categories, 'subCategories');
      final query = selectOnly(transactions)
        ..addColumns([totalAmt, totalCount])
        ..join([
          innerJoin(categories,
              categories.categoryPk.equalsExp(transactions.categoryFk)),
          leftOuterJoin(subCategories,
              subCategories.categoryPk.equalsExp(transactions.subCategoryFk)),
          leftOuterJoin(objectives,
              objectives.objectivePk.equalsExp(transactions.objectiveLoanFk)),
        ])
        ..where(
          onlyShowIfFollowsSearchFilters(
                transactions,
                searchFilters,
                joinedWithSubcategoriesTable: null,
                joinedWithCategories: false,
                joinedWithBudgets: false,
                joinedWithObjectives: false,
                joinedWithObjectiveLoans: null,
              ) &
              (cycleSettingsExtension == null
                  ? const Constant(true)
                  : onlyShowIfFollowCustomPeriodCycle(
                      transactions,
                      followCustomPeriodCycle,
                      cycleSettingsExtension: cycleSettingsExtension,
                      forcedDateTimeRange: forcedDateTimeRange,
                    )) &
              (transactions.objectiveLoanFk.isNull() |
                  objectives.archived.equals(false)) &
              (selectedTab == 0 && searchString != null
                  ? transactions.objectiveLoanFk.isNull()
                  : selectedTab == 1 && searchString != null
                      ? transactions.objectiveLoanFk.isNotNull()
                      : const Constant(true)) &
              (selectedTab == 0 ||
                      selectedTab == null ||
                      searchString == null ||
                      searchString == ""
                  ? (onlyShowTransactionBasedOnSearchQuery(
                      transactions,
                      searchString,
                      withCategories: true,
                      joinedWithSubcategoriesTable: subCategories,
                      joinedWithObjectiveLoans: null,
                    ))
                  // Only apply this tab specific total when searching
                  : ((objectives.name
                      .collate(Collate.noCase)
                      .like("%${searchString ?? ""}%")))) &
              transactions.paid.equals(true) &
              transactions.walletFk.equals(wallet.walletPk) &
              (isCredit == null
                  ? transactions.type
                          .equals(TransactionSpecialType.credit.index) |
                      transactions.type
                          .equals(TransactionSpecialType.debt.index) |
                      transactions.objectiveLoanFk.isNotNull()
                  : isCredit
                      ? transactions.type
                              .equals(TransactionSpecialType.credit.index) |
                          (transactions.objectiveLoanFk.isNotNull() &
                              objectives.income.equals(true))
                      : transactions.type
                              .equals(TransactionSpecialType.debt.index) |
                          (transactions.objectiveLoanFk.isNotNull() &
                              objectives.income.equals(false))),
        );
      mergedStreams.add(query.map((row) {
        // print(row.rawData.data);
        return TotalWithCount(
            total: (row.read(totalAmt) ?? 0) *
                (amountRatioToPrimaryCurrency(allWallets, wallet.currency)),
            count: row.read(totalCount) ?? 0);
      }).watchSingle());
    }
    return totalTotalWithCountStream(mergedStreams);
  }

  Stream<List<Transaction>> watchAllCreditDebtTransactions(
      bool? isCredit, String? searchString) {
    final $CategoriesTable subCategories = alias(categories, 'subCategories');
    final query = select(transactions).join([
      innerJoin(
          categories, categories.categoryPk.equalsExp(transactions.categoryFk)),
      leftOuterJoin(subCategories,
          subCategories.categoryPk.equalsExp(transactions.subCategoryFk)),
    ])
      ..orderBy([
        OrderingTerm.desc(transactions.paid),
        OrderingTerm.desc(transactions.dateCreated),
      ])
      ..where(onlyShowTransactionBasedOnSearchQuery(
            transactions,
            searchString,
            withCategories: true,
            joinedWithSubcategoriesTable: subCategories,
            joinedWithObjectiveLoans: null,
          ) &
          (isCredit == null
              ? transactions.type.equals(TransactionSpecialType.credit.index) |
                  transactions.type.equals(TransactionSpecialType.debt.index)
              : isCredit
                  ? transactions.type
                      .equals(TransactionSpecialType.credit.index)
                  : transactions.type
                      .equals(TransactionSpecialType.debt.index)));
    return query.map((row) => row.readTable(transactions)).watch();
  }

  Stream<TotalWithCount?> watchTotalCountOfTransactionsWithSearchFilters({
    required AllWallets allWallets,
    SearchFilters? searchFilters,
    DateTimeRange? forcedDateTimeRange,
    bool followCustomPeriodCycle = false,
    String? cycleSettingsExtension = "",
  }) {
    List<Stream<TotalWithCount?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt = transactions.amount.sum();
      final totalCount = transactions.transactionPk.count();
      final $CategoriesTable subCategories = alias(categories, 'subCategories');
      final query = selectOnly(transactions)
        ..addColumns([totalAmt, totalCount])
        ..join([
          innerJoin(categories,
              categories.categoryPk.equalsExp(transactions.categoryFk)),
          leftOuterJoin(subCategories,
              subCategories.categoryPk.equalsExp(transactions.subCategoryFk)),
          leftOuterJoin(objectives,
              objectives.objectivePk.equalsExp(transactions.objectiveLoanFk)),
        ])
        ..where(onlyShowIfFollowsSearchFilters(
              transactions,
              searchFilters,
              joinedWithSubcategoriesTable: null,
              joinedWithCategories: false,
              joinedWithBudgets: false,
              joinedWithObjectives: false,
              joinedWithObjectiveLoans: null,
            ) &
            (cycleSettingsExtension == null
                ? const Constant(true)
                : onlyShowIfFollowCustomPeriodCycle(
                    transactions,
                    followCustomPeriodCycle,
                    cycleSettingsExtension: cycleSettingsExtension,
                    forcedDateTimeRange: forcedDateTimeRange,
                  )) &
            transactions.paid.equals(true) &
            transactions.walletFk.equals(wallet.walletPk));
      mergedStreams.add(query.map((row) {
        // print(row.rawData.data);
        return TotalWithCount(
            total: (row.read(totalAmt) ?? 0) *
                (amountRatioToPrimaryCurrency(allWallets, wallet.currency)),
            count: row.read(totalCount) ?? 0);
      }).watchSingle());
    }
    return totalTotalWithCountStream(mergedStreams);
  }

  Stream<List<int?>> watchTotalCountOfTransactionsInCategory(
      String categoryPk) {
    final totalCount = transactions.transactionPk.count();
    final query = selectOnly(transactions)
      ..addColumns([totalCount])
      ..where(transactions.categoryFk.equals(categoryPk));
    return query.map((row) => row.read(totalCount)).watch();
  }

  Stream<List<int?>> watchTotalCountOfTransactionsInSubCategory(
      String categoryPk) {
    final totalCount = transactions.transactionPk.count();
    final query = selectOnly(transactions)
      ..addColumns([totalCount])
      ..where(transactions.subCategoryFk.equals(categoryPk));
    return query.map((row) => row.read(totalCount)).watch();
  }

  Future<int?> getTotalCountOfTransactionsInBudget(String budgetPk) async {
    final totalCount = transactions.transactionPk.count();
    final query = selectOnly(transactions)
      ..where(transactions.sharedReferenceBudgetPk.equals(budgetPk))
      ..addColumns([totalCount]);
    final result = await query.map((row) => row.read(totalCount)).getSingle();
    return result;
  }

  (Stream<int?>, Future<int?>) getTotalCountOfTransactionsInObjective(
      String objectivePk) {
    final totalCount = transactions.transactionPk.count();
    final query = selectOnly(transactions)
      ..where(transactions.objectiveFk.equals(objectivePk) |
          transactions.objectiveLoanFk.equals(objectivePk))
      ..addColumns([totalCount]);
    final result = query.map((row) => row.read(totalCount));
    return (result.watchSingle(), result.getSingle());
  }

  // get all transactions that occurred in a given time period that belong to categories
  Stream<List<Transaction>> getTransactionsInTimeRangeFromCategories(
    DateTime start,
    DateTime end,
    List<String>? categoryFks,
    List<String>? categoryFksExclude,
    bool isPaidOnly,
    bool? isIncome,
    List<BudgetTransactionFilters>? budgetTransactionFilters,
    List<String>? memberTransactionFilters, {
    String? member,
    String? onlyShowTransactionsBelongingToBudgetPk,
    Budget? budget,
    List<String>? walletPks,
    bool followCustomPeriodCycle = false,
    String cycleSettingsExtension = "",
    SearchFilters? searchFilters,
    DateTimeRange? forcedDateTimeRange,
  }) {
    DateTime startDate = start.justDay();
    DateTime endDate = end.justDay();
    return (select(transactions)
          ..where((tbl) {
            return onlyShowIfFollowsSearchFilters(
                  transactions,
                  searchFilters,
                  joinedWithSubcategoriesTable: null,
                  joinedWithCategories: false,
                  joinedWithBudgets: false,
                  joinedWithObjectives: false,
                  joinedWithObjectiveLoans: null,
                ) &
                isInCategory(tbl, categoryFks, categoryFksExclude) &
                evaluateIfNull(tbl.paid.equals(true), isPaidOnly, true) &
                onlyShowIfFollowCustomPeriodCycle(
                  transactions,
                  followCustomPeriodCycle,
                  cycleSettingsExtension: cycleSettingsExtension,
                  forcedDateTimeRange: forcedDateTimeRange,
                ) &
                onlyShowIfFollowsFilters(tbl,
                    budget: budget,
                    budgetTransactionFilters: budgetTransactionFilters,
                    memberTransactionFilters: memberTransactionFilters) &
                onlyShowBasedOnTimeRange(tbl, startDate, endDate, budget) &
                onlyShowIfMember(tbl, member) &
                onlyShowIfNotExcludedFromBudget(tbl, budget?.budgetPk) &
                onlyShowIfCertainBudget(
                    tbl, onlyShowTransactionsBelongingToBudgetPk) &
                onlyShowBasedOnWalletFks(tbl, walletPks) &
                onlyShowBasedOnWalletFks(tbl, budget?.walletFks) &
                onlyShowBasedOnIncome(tbl, isIncome);
          })
          ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)]))
        .watch();
  }

  // Related query: watchTotalNetBeforeStartDateTransactionCategoryWithDay
  Stream<double?> watchTotalNetBeforeStartDate({
    required SearchFilters? searchFilters,
    required AllWallets allWallets,
    required DateTime startDate,
    required bool? isIncome,
  }) {
    // the date, which acts as the end point and everything before this day is inclusive
    // for onlyShowBasedOnTimeRange, but we don't want to include this day
    List<Stream<double?>> mergedStreams = [];
    for (TransactionWallet wallet in allWallets.list) {
      final totalAmt =
          transactions.amount.sum(filter: transactions.paid.equals(true));
      final query = selectOnly(transactions)
        ..addColumns([totalAmt])
        ..where(
          transactions.walletFk.equals(wallet.walletPk) &
              // This needs to be isSmallerThanValue
              // otherwise midnight transactions on start of month
              // will be counted twice in all spending page cumulative total!
              transactions.dateCreated.isSmallerThanValue(startDate) &
              onlyShowIfFollowsSearchFilters(
                transactions,
                searchFilters,
                joinedWithSubcategoriesTable: null,
                joinedWithCategories: false,
                joinedWithBudgets: false,
                joinedWithObjectives: false,
                joinedWithObjectiveLoans: null,
              ) &
              onlyShowBasedOnIncome(transactions, isIncome),
        );
      mergedStreams.add(query
          .map((row) =>
              (row.read(totalAmt) ?? 0) *
              (amountRatioToPrimaryCurrency(allWallets, wallet.currency)))
          .watchSingle());
    }
    return totalDoubleStream(mergedStreams);
  }

  Stream<EarliestLatestDateTime?> watchEarliestLatestTransactionDateTime({
    required SearchFilters? searchFilters,
    bool? paid = true,
  }) {
    final query = select(transactions)
      ..where((t) =>
          (paid == null ? const Constant(true) : t.paid.equals(paid)) &
          onlyShowIfFollowsSearchFilters(
            t,
            searchFilters,
            joinedWithSubcategoriesTable: null,
            joinedWithCategories: false,
            joinedWithBudgets: false,
            joinedWithObjectives: false,
            joinedWithObjectiveLoans: null,
          ))
      ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)]);

    return query.watch().map((rows) {
      if (rows.isNotEmpty) {
        return EarliestLatestDateTime(
            earliest: rows.first.dateCreated, latest: rows.last.dateCreated);
      } else {
        return null;
      }
    });
  }

  Future<Transaction> getTransactionFromPk(String transactionPk) {
    return (select(transactions)
          ..where((t) => t.transactionPk.equals(transactionPk)))
        .getSingle();
  }

  Future<Transaction?> tryGetTransactionFromPk(String transactionPk) {
    return (select(transactions)
          ..where((t) => t.transactionPk.equals(transactionPk)))
        .getSingleOrNull();
  }

  Future<List<Transaction>> getTransactionsFromPk(List<String> transactionPks) {
    return (select(transactions)
          ..where((t) => t.transactionPk.isIn(transactionPks)))
        .get();
  }

  Future<List<Transaction>> getTransactionsSortedFromPk(
      List<String> transactionPks) {
    return (select(transactions)
          ..where((t) => t.transactionPk.isIn(transactionPks))
          ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)]))
        .get();
  }

  Future<Transaction?> findDuplicateTransaction({
    required double amount,
    required DateTime timestamp,
    String? name,
    Duration window = const Duration(minutes: 5),
  }) async {
    final start = timestamp.subtract(window);
    final end = timestamp.add(window);
    final matching = await (select(transactions)
          ..where((t) {
            return (t.amount.equals(amount.abs()) | t.amount.equals(-amount.abs())) &
                t.dateCreated.isBiggerOrEqualValue(start) &
                t.dateCreated.isSmallerOrEqualValue(end);
          }))
        .get();

    if (matching.isEmpty) return null;
    if (name == null || name.trim().isEmpty) return matching.first;

    final targetName = name.trim().toLowerCase();
    // 1. Exact match
    for (final tx in matching) {
      if (tx.name.trim().toLowerCase() == targetName) return tx;
    }

    // 2. Substring or word-overlap match (e.g. "Swiggy" vs "SWIGGY BANGALORE" or "Uber" vs "Uber India")
    for (final tx in matching) {
      final txLower = tx.name.trim().toLowerCase();
      if (txLower.contains(targetName) || targetName.contains(txLower)) {
        return tx;
      }
    }

    // 3. Fallback: If amount is identical within the short window (e.g. 5 minutes)
    // and both transactions are automated, it is almost certainly the exact same charge from multiple SMS/push sources
    for (final tx in matching) {
      if (tx.methodAdded == MethodAdded.email) {
        return tx;
      }
    }

    // Otherwise return first matching amount in the window if within tight 2 minutes
    final tightStart = timestamp.subtract(const Duration(minutes: 2));
    final tightEnd = timestamp.add(const Duration(minutes: 2));
    for (final tx in matching) {
      if (tx.dateCreated.isAfter(tightStart) && tx.dateCreated.isBefore(tightEnd)) {
        return tx;
      }
    }

    return null;
  }

  // transactions not belonging to a category should be deleted
  Future<bool> deleteWanderingTransactions() async {
    List<TransactionCategory> allCategories = await getAllCategories();
    List<String> categoryPks =
        allCategories.map((category) => category.categoryPk).toList();
    List<Transaction> wanderingTransactions = await (select(transactions)
          ..where((t) => t.categoryFk.isNotIn(categoryPks)))
        .get();
    for (Transaction transaction in wanderingTransactions) {
      await deleteTransaction(transaction.transactionPk,
          updateSharedEntry: true);
    }
    if (wanderingTransactions.isNotEmpty) {
      print(
          "Deleted wandering transactions (transactions without an existing category)");
    }
    return true;
  }

  Stream<List<TransactionWithCount>> getCommonTransactions() {
    // Database dates stored in seconds since epoch
    final int threeMonthsAgo =
        DateTime.now().subtract(const Duration(days: 60)).millisecondsSinceEpoch ~/
            1000;

    return customSelect(
      // and name != \'\' (users may use subcategory transactions that are repeated, might not have a title)
      'SELECT *, COUNT(*) as "count" FROM transactions WHERE date_created >= $threeMonthsAgo and type IS NULL GROUP BY transactions.category_fk, transactions.name ORDER BY count DESC, MAX(date_created) DESC LIMIT 5',
      readsFrom: {transactions},
    ).watch().map((rows) {
      return rows
          .map((row) => TransactionWithCount(
                transaction: transactions.map(row.data),
                count: row.read<int>('count'),
              ))
          .toList();
    });
  }

  // Created within a second, is of the opposite polarity
  // category type of balance transaction
  // Is not the current balance transaction
  Future<Transaction?> getCloselyRelatedBalanceCorrectionTransaction(
      Transaction originalBalanceCorrection) async {
    bool isOtherIncome = !originalBalanceCorrection.income;
    DateTime otherDateTime = originalBalanceCorrection.dateCreated;
    try {
      // In the future can take advantage of pairedTransactionFk!
      Transaction? pairedTransaction = await (select(transactions)
            ..where((t) =>
                t.pairedTransactionFk
                    .equals(originalBalanceCorrection.transactionPk) |
                t.transactionPk.equals(
                    originalBalanceCorrection.pairedTransactionFk ?? "")))
          .getSingleOrNull();
      if (pairedTransaction != null) {
        print("Found related transaction with pairing!");
        return pairedTransaction;
      }

      return (await (select(transactions)
                ..where(
                  (t) =>
                      t.categoryFk.equals("0") &
                      evaluateIfNull(
                        t.type
                            .equals(originalBalanceCorrection.type?.index ?? 0),
                        originalBalanceCorrection.type?.index,
                        true,
                      ) &
                      t.transactionPk
                          .equals(originalBalanceCorrection.transactionPk)
                          .not() &
                      t.income.equals(isOtherIncome) &
                      t.dateCreated.isBetweenValues(
                        DateTime(
                          otherDateTime.year,
                          otherDateTime.month,
                          otherDateTime.day,
                          otherDateTime.hour,
                          otherDateTime.minute,
                          otherDateTime.second - 1,
                        ),
                        DateTime(
                          otherDateTime.year,
                          otherDateTime.month,
                          otherDateTime.day,
                          otherDateTime.hour,
                          otherDateTime.minute,
                          otherDateTime.second + 1,
                        ),
                      ),
                ))
              .get())
          .firstOrNull;
    } catch (e) {
      print("No relating transfer transaction found");
    }
    return null;
  }

  // This corresponds to the logic set out when adding a transaction
  // A comparison is made with what fields are replaced
  Future updateCloselyRelatedBalanceTransfer(
    AllWallets allWallets,
    Transaction originalBalanceCorrection,
    Transaction closeBalanceCorrection,
  ) async {
    closeBalanceCorrection = originalBalanceCorrection.copyWith(
      // Don't change the paired transactionFk either
      pairedTransactionFk: Value(closeBalanceCorrection.pairedTransactionFk),
      transactionPk: closeBalanceCorrection.transactionPk,
      walletFk: closeBalanceCorrection.walletFk,
      name: closeBalanceCorrection.name,
      note: closeBalanceCorrection.note,
      income: closeBalanceCorrection.income,
      objectiveFk: Value(closeBalanceCorrection.objectiveFk),
      objectiveLoanFk: Value(closeBalanceCorrection.objectiveLoanFk),
      amount: originalBalanceCorrection.amount.abs() *
          double.parse(
            (closeBalanceCorrection.income
                    ? getAmountRatioWalletTransferTo(
                        allWallets,
                        closeBalanceCorrection.walletFk,
                        enteredAmountWalletPk:
                            originalBalanceCorrection.walletFk,
                      )
                    : getAmountRatioWalletTransferFrom(
                        allWallets,
                        closeBalanceCorrection.walletFk,
                        enteredAmountWalletPk:
                            originalBalanceCorrection.walletFk,
                      ))
                .toString(),
          ),
    );
    print(closeBalanceCorrection);
    return await createOrUpdateTransaction(closeBalanceCorrection,
        insert: false);
  }

  Future<Transaction?> findRecentDuplicateTransaction({
    required double amount,
    required String name,
    required bool income,
    Duration window = const Duration(minutes: 15),
  }) async {
    final DateTime cutoff = DateTime.now().subtract(window);
    final String normalizedName = name.trim().toLowerCase();
    final List<Transaction> candidates = await (select(transactions)
          ..where((t) =>
              t.dateCreated.isBiggerOrEqualValue(cutoff) &
              t.income.equals(income))
          ..orderBy([(t) => OrderingTerm.desc(t.dateCreated)])
          ..limit(20))
        .get();
    for (final Transaction t in candidates) {
      if ((t.amount - amount).abs() < 0.001 &&
          t.name.trim().toLowerCase() == normalizedName) {
        return t;
      }
    }
    return null;
  }

  Stream<List<Budget>> watchAllExcludedTransactionsBudgetsInUse() {
    return customSelect(
      "SELECT DISTINCT budgets.* FROM transactions INNER JOIN budgets ON transactions.budget_fks_exclude LIKE '%' || budgets.budget_pk || '%'",
      readsFrom: {transactions, budgets},
    ).watch().map((rows) {
      return rows.map((row) => budgets.map(row.data)).toList();
    });
  }
}
