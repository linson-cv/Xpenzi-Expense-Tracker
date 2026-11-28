part of '../tables.dart';

extension TitleScannerQueries on FinanceDatabase {
  List<TransactionAssociatedTitleWithCategory>
      removeDuplicateTransactionAssociatedTitleWithCategory(
    List<TransactionAssociatedTitleWithCategory> inputList,
  ) {
    Set<String> uniqueTitlePks = <String>{};
    List<TransactionAssociatedTitleWithCategory> result = [];

    for (TransactionAssociatedTitleWithCategory associatedTitleWithCategory
        in inputList) {
      if (uniqueTitlePks
          .add(associatedTitleWithCategory.title.associatedTitlePk)) {
        result.add(associatedTitleWithCategory);
      }
    }

    return result;
  }

  Future<List<TransactionAssociatedTitleWithCategory>>
      getSimilarAssociatedTitles({
    required String title,
    List<String> excludeTitles = const [],
    int? limit,
    int? offset,
    bool alsoSearchCategories = true,
    bool tryToCompleteSearch = false,
  }) async {
    limit = limit ?? DEFAULT_LIMIT;

    List<TransactionAssociatedTitleWithCategory> list =
        (await (select(associatedTitles).join([
      innerJoin(categories,
          categories.categoryPk.equalsExp(associatedTitles.categoryFk)),
    ])
                  ..where(associatedTitles.title
                          .collate(Collate.noCase)
                          .like("%$title%") &
                      associatedTitles.title.isNotIn(excludeTitles))
                  // Group by happens before the orderby,
                  // so we get titles with the least order if they are grouped
                  // Therefore we cannot use group by
                  //..groupBy([associatedTitles.title])
                  // Remove duplicate title titles only if not searching categories
                  ..orderBy([OrderingTerm.desc(associatedTitles.order)])
                  ..limit(limit, offset: offset ?? DEFAULT_OFFSET))
                .get())
            .map((rows) {
      return TransactionAssociatedTitleWithCategory(
        title: rows.readTable(associatedTitles),
        category: rows.readTable(categories),
        type: TitleType.TitleExists,
      );
    }).toList();

    if (list.length > limit) return list;
    if (limit - list.length < 0) {
      limit = 0;
    } else {
      limit = limit - list.length;
    }

    // Search based on individual words
    if (tryToCompleteSearch) {
      list.addAll((await (select(associatedTitles).join([
        innerJoin(categories,
            categories.categoryPk.equalsExp(associatedTitles.categoryFk)),
      ])
                ..where(associatedTitles.title
                    .collate(Collate.noCase)
                    .isIn(title.split(" ")))
                ..orderBy([OrderingTerm.desc(associatedTitles.order)])
                ..limit(limit, offset: offset ?? DEFAULT_OFFSET))
              .get())
          .map((rows) {
        TransactionAssociatedTitle foundTitle =
            rows.readTable(associatedTitles);
        return TransactionAssociatedTitleWithCategory(
          title: foundTitle.copyWith(
              title: completePartialTitle(title, foundTitle.title)),
          category: rows.readTable(categories),
          type: TitleType.PartialTitleExists,
          partialTitleString: foundTitle.title,
        );
      }).toList());
    }

    if (list.length > limit) {
      return removeDuplicateTransactionAssociatedTitleWithCategory(list);
    }
    if (limit - list.length < 0) {
      limit = 0;
    } else {
      limit = limit - list.length;
    }

    // // Search based on last word, complete last word
    // String? lastWord = title.split(" ").lastOrNull;
    // if (lastWord != null && lastWord.trim() != "" && lastWord.length > 1)
    //   list.addAll((await (select(associatedTitles).join([
    //     innerJoin(categories,
    //         categories.categoryPk.equalsExp(associatedTitles.categoryFk)),
    //   ])
    //             ..where(associatedTitles.title
    //                 .collate(Collate.noCase)
    //                 .like("%" + lastWord + "%"))
    //             ..orderBy([OrderingTerm.desc(associatedTitles.order)])
    //             ..limit(limit, offset: offset ?? DEFAULT_OFFSET))
    //           .get())
    //       .map((rows) {
    //     TransactionAssociatedTitle foundTitle =
    //         rows.readTable(associatedTitles);
    //     return TransactionAssociatedTitleWithCategory(
    //       title: foundTitle.copyWith(
    //           title: completePartialTitle(title, foundTitle.title)),
    //       category: rows.readTable(categories),
    //       type: TitleType.PartialTitleExists,
    //       partialTitleString: foundTitle.title,
    //     );
    //   }).toList());

    // if (alsoSearchCategories == false || list.length > limit)
    //   return removeDuplicateTransactionAssociatedTitleWithCategory(list);
    // if (limit - list.length < 0)
    //   limit = 0;
    // else
    //   limit = limit - list.length;

    // Search category names
    if (alsoSearchCategories) {
      list.addAll((await (select(categories)
                ..where((c) =>
                    c.name.collate(Collate.noCase).like("%$title%"))
                ..orderBy([
                  (c) => OrderingTerm.asc(c.mainCategoryPk),
                  (c) => OrderingTerm.asc(c.order),
                ])
                ..limit(limit, offset: offset ?? DEFAULT_OFFSET))
              .get())
          .map((TransactionCategory category) {
        return TransactionAssociatedTitleWithCategory(
          title: TransactionAssociatedTitle(
            associatedTitlePk: "-1",
            categoryFk: category.categoryPk,
            title: category.name,
            dateCreated: category.dateCreated,
            order: -1,
            isExactMatch: false,
            archived: false,
          ),
          category: category,
          type: category.mainCategoryPk == null
              ? TitleType.CategoryName
              : TitleType.SubCategoryName,
        );
      }).toList());
    }

    return removeDuplicateTransactionAssociatedTitleWithCategory(list);
  }

  String completePartialTitle(String typedText, String titleText) {
    if (typedText.toLowerCase().contains(titleText.toLowerCase())) {
      return typedText.replaceAllMapped(
          RegExp(titleText, caseSensitive: false), (match) => titleText);
    } else {
      List<String> splitText = typedText.split(" ");
      if (splitText.isNotEmpty) {
        splitText.removeLast();
      }
      return "${splitText.join(" ")} $titleText";
    }
  }

  Stream<List<ScannerTemplate>> watchAllScannerTemplates(
      {int? limit, int? offset}) {
    return (select(scannerTemplates)
          ..orderBy([(s) => OrderingTerm.asc(s.dateCreated)])
          ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET))
        .watch();
  }

  Future<List<ScannerTemplate>> getAllScannerTemplates(
      {int? limit, int? offset}) {
    return (select(scannerTemplates)
          ..orderBy([(s) => OrderingTerm.asc(s.dateCreated)])
          ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET))
        .get();
  }

  Future<List<TransactionAssociatedTitle>> getAllNewAssociatedTitles(
      DateTime lastSynced) {
    return (select(associatedTitles)
          ..where((tbl) =>
              tbl.dateTimeModified.isBiggerOrEqualValue(lastSynced) |
              tbl.dateTimeModified.isNull()))
        .get();
  }

  Future<List<ScannerTemplate>> getAllNewScannerTemplates(DateTime lastSynced) {
    return (select(scannerTemplates)
          ..where((tbl) =>
              tbl.dateTimeModified.isBiggerOrEqualValue(lastSynced) |
              tbl.dateTimeModified.isNull()))
        .get();
  }

  //create or update a new wallet
  Future<int> createOrUpdateScannerTemplate(ScannerTemplate scannerTemplate,
      {bool insert = false}) {
    scannerTemplate =
        scannerTemplate.copyWith(dateTimeModified: Value(DateTime.now()));
    ScannerTemplatesCompanion companionToInsert =
        scannerTemplate.toCompanion(true);

    if (insert) {
      // Use auto incremented ID when inserting
      companionToInsert =
          companionToInsert.copyWith(scannerTemplatePk: const Value.absent());
    }

    return into(scannerTemplates)
        .insert((companionToInsert), mode: InsertMode.insertOrReplace);
  }

  Stream<List<TransactionAssociatedTitleWithCategory>> watchAllAssociatedTitles(
      {String? searchFor, int? limit, int? offset}) {
    return (select(associatedTitles).join([
      // Inner instead of outer because transaction category is required
      // If we do an outer join and the title does not have a category, the query will fail
      innerJoin(categories,
          categories.categoryPk.equalsExp(associatedTitles.categoryFk)),
    ])
          ..where(searchFor == null
              ? const Constant(true)
              : associatedTitles.title
                  .collate(Collate.noCase)
                  .like("%$searchFor%"))
          ..orderBy([OrderingTerm.desc(associatedTitles.order)])
        // ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET)
        )
        .watch()
        .map((rows) => rows.map((row) {
              return TransactionAssociatedTitleWithCategory(
                title: row.readTable(associatedTitles),
                category: row.readTable(categories),
                type: TitleType.TitleExists,
              );
            }).toList());
  }

  Future<List<TransactionAssociatedTitle>> getAllAssociatedTitles(
      {int? limit, int? offset}) {
    return (select(associatedTitles)
          ..orderBy([(t) => OrderingTerm.desc(t.order)])
        // ..limit(limit ?? DEFAULT_LIMIT, offset: offset ?? DEFAULT_OFFSET)
        )
        .get();
  }

  Stream<List<TransactionAssociatedTitle>> watchAllAssociatedTitlesInCategory(
      String categoryFk,
      {int? limit}) {
    return (select(associatedTitles)
          ..where((t) => t.categoryFk.equals(categoryFk))
          ..orderBy([(t) => OrderingTerm.desc(t.order)])
          ..limit(
            limit ?? DEFAULT_LIMIT,
          ))
        .watch();
  }

  Future<List<TransactionAssociatedTitle>> getAllAssociatedTitlesInCategory(
    String categoryFk,
  ) {
    return (select(associatedTitles)
          ..where((t) => t.categoryFk.equals(categoryFk))
          ..orderBy([(t) => OrderingTerm.asc(t.order)]))
        .get();
  }

  (Stream<TransactionAssociatedTitle>, Future<TransactionAssociatedTitle>)
      getAssociatedTitleInstance(String associatedTitlePk) {
    final SimpleSelectStatement<$AssociatedTitlesTable,
        TransactionAssociatedTitle> query = (select(associatedTitles)
      ..where((t) => t.associatedTitlePk.equals(associatedTitlePk)));
    final stream = query.watchSingleOrNull().map((t) =>
        t ??
        TransactionAssociatedTitle(
          associatedTitlePk: associatedTitlePk,
          categoryFk: "0",
          title: "",
          dateCreated: DateTime.now(),
          dateTimeModified: null,
          order: 0,
          isExactMatch: false,
          archived: false,
        ));
    final future = query.getSingleOrNull().then((t) =>
        t ??
        TransactionAssociatedTitle(
          associatedTitlePk: associatedTitlePk,
          categoryFk: "0",
          title: "",
          dateCreated: DateTime.now(),
          dateTimeModified: null,
          order: 0,
          isExactMatch: false,
          archived: false,
        ));
    return (stream, future);
  }

  //create or update a new associatedTitle
  Future<int> createOrUpdateAssociatedTitle(
    TransactionAssociatedTitle associatedTitle, {
    insert = false,
  }) {
    associatedTitle =
        associatedTitle.copyWith(title: associatedTitle.title.trim());
    associatedTitle =
        associatedTitle.copyWith(dateTimeModified: Value(DateTime.now()));
    AssociatedTitlesCompanion companionToInsert =
        associatedTitle.toCompanion(true);

    if (insert) {
      // Use auto incremented ID when inserting
      companionToInsert =
          companionToInsert.copyWith(associatedTitlePk: const Value.absent());
    }

    return into(associatedTitles)
        .insert((companionToInsert), mode: InsertMode.insertOrReplace);
  }

  Future moveAssociatedTitle(
      String associatedTitlePk, int newPosition, int oldPosition) async {
    List<TransactionAssociatedTitle> associatedTitlesList =
        await (select(associatedTitles)
              ..orderBy([(t) => OrderingTerm.asc(t.order)]))
            .get();
    await batch((batch) {
      if (newPosition > oldPosition) {
        for (TransactionAssociatedTitle associatedTitle
            in associatedTitlesList) {
          batch.update(
            associatedTitles,
            AssociatedTitlesCompanion(
              order: Value(associatedTitle.order - 1),
              dateTimeModified: Value(DateTime.now()),
            ),
            where: (t) =>
                t.associatedTitlePk.equals(associatedTitle.associatedTitlePk) &
                t.order.isBiggerOrEqualValue(oldPosition) &
                t.order.isSmallerOrEqualValue(newPosition),
          );
        }
      } else {
        for (TransactionAssociatedTitle associatedTitle
            in associatedTitlesList) {
          batch.update(
            associatedTitles,
            AssociatedTitlesCompanion(
              order: Value(associatedTitle.order + 1),
              dateTimeModified: Value(DateTime.now()),
            ),
            where: (t) =>
                t.associatedTitlePk.equals(associatedTitle.associatedTitlePk) &
                t.order.isBiggerOrEqualValue(newPosition) &
                t.order.isSmallerOrEqualValue(oldPosition),
          );
        }
      }
      batch.update(
        associatedTitles,
        AssociatedTitlesCompanion(
          order: Value(newPosition),
          dateTimeModified: Value(DateTime.now()),
        ),
        where: (t) => t.associatedTitlePk.equals(associatedTitlePk),
      );
    });
  }

  Future<bool> fixDuplicateAssociatedTitles() async {
    List<Map<String, String>> duplicatedTitles = (await customSelect(
      'SELECT associated_titles.* FROM (SELECT title, category_fk FROM associated_titles GROUP BY title, category_fk HAVING COUNT(*) >= 2) T1 JOIN associated_titles ON T1.title = associated_titles.title AND T1.category_fk = associated_titles.category_fk ORDER BY associated_titles.title, associated_titles."order" DESC',
      readsFrom: {associatedTitles},
    ).get())
        .map((row) {
      return {
        "associated_title_pk": row.read<String>('associated_title_pk'),
        "title": row.read<String>('title')
      };
    }).toList();

    Set<String> seenTitles = {};
    Set<String> titlesToDelete = {};

    for (Map<String, String> entry in duplicatedTitles) {
      String title = entry['title']!;
      if (seenTitles.contains(title)) {
        titlesToDelete.add(entry['associated_title_pk'] ?? "");
      } else {
        seenTitles.add(title);
      }
    }

    if (duplicatedTitles.isNotEmpty) {
      await batch((batch) {
        batch.deleteWhere(
            associatedTitles, (t) => t.associatedTitlePk.isIn(titlesToDelete));
      });
      print("Removed ${duplicatedTitles.length} titles");
    }

    return true;
  }

  Future<bool> fixOrderAssociatedTitles() async {
    List<TransactionAssociatedTitle> associatedTitlesList =
        await (select(associatedTitles)
              ..orderBy([(t) => OrderingTerm.asc(t.order)]))
            .get();
    bool requiresUpdate = false;
    for (int i = 0; i < associatedTitlesList.length; i++) {
      if (associatedTitlesList[i].order != i && requiresUpdate == false) {
        requiresUpdate = true;
      }
      associatedTitlesList[i] = associatedTitlesList[i].copyWith(
        order: i,
        // Don't update the dateTimeModified, opening the page will cause them all to have a new dateTimeModified... when something was actually not modified
        // dateTimeModified: Value(DateTime.now()),
      );
    }
    if (requiresUpdate) {
      print("Fixing order for titles");
      await batch((batch) {
        batch.insertAll(associatedTitles, associatedTitlesList,
            mode: InsertMode.replace);
      });
    }

    return true;
  }

  Future<bool> shiftAssociatedTitles(
      int direction, int pastIndexIncluding) async {
    List<TransactionAssociatedTitle> associatedTitlesList =
        await (select(associatedTitles)
              ..orderBy([(t) => OrderingTerm.asc(t.order)]))
            .get();
    if (direction == -1 || direction == 1) {
      List<TransactionAssociatedTitle> associatedTitlesNeedUpdating = [];
      for (TransactionAssociatedTitle associatedTitle in associatedTitlesList) {
        if (associatedTitle.order >= pastIndexIncluding) {
          associatedTitlesNeedUpdating.add(associatedTitle.copyWith(
            order: associatedTitle.order + direction,
            dateTimeModified: Value(DateTime.now()),
          ));
        }
      }
      await batch((batch) {
        batch.insertAll(associatedTitles, associatedTitlesNeedUpdating,
            mode: InsertMode.replace);
      });
    } else {
      return false;
    }
    return true;
  }

  Future<List<int?>> getTotalCountOfAssociatedTitles() async {
    final totalCount = associatedTitles.associatedTitlePk.count();
    final query = selectOnly(associatedTitles)..addColumns([totalCount]);
    return query.map((row) => row.read(totalCount)).get();
  }

  Future<bool> createBatchAssociatedTitlesOnly(
      List<AssociatedTitlesCompanion> titlesInserting) async {
    await batch((batch) {
      batch.insertAll(associatedTitles, titlesInserting,
          mode: InsertMode.insert);
    });
    return true;
  }

  // Future<bool> createOrUpdateBatchScannerTemplatesOnly(
  //     List<ScannerTemplate> templatesInserting) async {
  //   await batch((batch) {
  //     batch.insertAll(scannerTemplates, templatesInserting,
  //         mode: InsertMode.insertOrReplace);
  //   });
  //   return true;
  // }

  // This doesn't handle order of titles!
  Future<bool> updateBatchAssociatedTitlesOnly(
      List<TransactionAssociatedTitle> associatedTitlesInserting) async {
    await batch((batch) {
      batch.insertAll(associatedTitles, associatedTitlesInserting,
          mode: InsertMode.insertOrReplace);
    });
    return true;
  }

  Future<int> getAmountOfAssociatedTitles() async {
    return (await select(associatedTitles).get()).length;
  }

  Future<ScannerTemplate> getScannerTemplateInstance(String scannerTemplatePk) {
    return (select(scannerTemplates)
          ..where((s) => s.scannerTemplatePk.equals(scannerTemplatePk)))
        .getSingle();
  }

  //delete associatedTitles that belong to specific category key
  Future deleteCategoryTitles(String categoryPk) async {
    List<TransactionAssociatedTitle> titlesToDelete =
        await (select(associatedTitles)
              ..where((t) => t.categoryFk.equals(categoryPk)))
            .get();
    List<String> titlePks =
        titlesToDelete.map((title) => title.associatedTitlePk).toList();
    await createDeleteLogs(DeleteLogType.TransactionAssociatedTitle, titlePks);
    await (delete(associatedTitles)
          ..where((t) => t.categoryFk.equals(categoryPk)))
        .go();
    await fixOrderAssociatedTitles();
    return;
  }

  Future deleteScannerTemplate(String scannerTemplatePk) async {
    await createDeleteLog(DeleteLogType.ScannerTemplate, scannerTemplatePk);
    return (delete(scannerTemplates)
          ..where((s) => s.scannerTemplatePk.equals(scannerTemplatePk)))
        .go();
  }

  //delete associated title given key
  Future deleteAssociatedTitle(String associatedTitlePk, int order) async {
    await database.shiftAssociatedTitles(-1, order);
    await createDeleteLog(
        DeleteLogType.TransactionAssociatedTitle, associatedTitlePk);
    return (delete(associatedTitles)
          ..where((t) => t.associatedTitlePk.equals(associatedTitlePk)))
        .go();
  }

  // titles not belonging to a category should be deleted
  Future<bool> deleteWanderingTitles() async {
    List<TransactionCategory> allCategories =
        await getAllCategories(includeSubCategories: true);
    List<String> categoryPks =
        allCategories.map((category) => category.categoryPk).toList();

    Set<String> wanderingTitles = (await (select(associatedTitles)
              ..where((t) => t.categoryFk.isNotIn(categoryPks)))
            .get())
        .map((e) => e.associatedTitlePk)
        .toSet();

    if (wanderingTitles.isNotEmpty) {
      await batch((batch) {
        batch.deleteWhere(
            associatedTitles, (t) => t.associatedTitlePk.isIn(wanderingTitles));
      });
      print("Deleted wandering titles (titles without an existing category) ${wanderingTitles.length}");
      await fixOrderAssociatedTitles();
    }
    return true;
  }
}
