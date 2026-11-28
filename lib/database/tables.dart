import 'package:budget/functions.dart';
import 'package:budget/pages/addBudgetPage.dart';
import 'package:budget/pages/homePage/homePageLineGraph.dart';
import 'package:budget/pages/objectivesListPage.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/firebaseAuthGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/shareBudget.dart';
import 'package:budget/struct/syncClient.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/periodCyclePicker.dart';
import 'package:budget/widgets/walletEntry.dart';
import 'package:cloud_firestore/cloud_firestore.dart' hide Constant, Expression, Index;
import 'dart:async';
import 'package:async/async.dart';
import 'package:drift/drift.dart';
export 'platform/shared.dart';
import 'dart:convert';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:flutter/foundation.dart';
import 'schema_versions.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:budget/pages/activityPage.dart';

import 'package:flutter/material.dart' show RangeValues;
part 'database_enums_converters.dart';
part 'database_schema_tables.dart';
part 'database_models.dart';
part 'queries/wallet_queries.dart';
part 'queries/category_queries.dart';
part 'queries/budget_queries.dart';
part 'queries/objective_queries.dart';
part 'queries/title_scanner_queries.dart';
part 'queries/sync_settings_queries.dart';
part 'queries/transaction_queries.dart';
part 'tables.g.dart';

int schemaVersionGlobal = 49;

// To update and migrate the database, check the README

// Character Limits
const int NAME_LIMIT = 250;
const int NOTE_LIMIT = 500;
const int COLOUR_LIMIT = 50;

// Query Constants
const int DEFAULT_LIMIT = 100000;
const int DEFAULT_OFFSET = 0;

// Tables, enums, converters, and data models live in the part files above.
// bool canAddToBudget(bool? income, TransactionSpecialType? transactionType) {
//   return income != true &&
//       transactionType != TransactionSpecialType.credit &&
//       transactionType != TransactionSpecialType.debt;
// }

// when adding a new table, make sure to enable syncing and that
// all relevant delete queries create delete logs
// Modify processSyncLogs to process the update/creation and delete!
// Modify syncData to process the newly created!
@DriftDatabase(tables: [
  Wallets,
  Transactions,
  Categories,
  CategoryBudgetLimits,
  // Labels,
  AssociatedTitles,
  Budgets,
  AppSettings,
  ScannerTemplates,
  DeleteLogs,
  Objectives,
  Tags,
  TransactionToTagLinks,
])
class FinanceDatabase extends _$FinanceDatabase {
  // FinanceDatabase() : super(_openConnection());
  FinanceDatabase(super.e);

  // you should bump this number whenever you change or add a table definition
  @override
  int get schemaVersion => schemaVersionGlobal;

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (Migrator m) async {
        await m.createAll();
      },
      // import 'package:drift_dev/api/migrations.dart';
      // beforeOpen: (details) async {
      //   try {
      //     await validateDatabaseSchema();
      //   } catch (e) {
      //     print("Database mismatch " + e.toString());
      //   }
      // },
      onUpgrade: (migrator, from, to) async {
        print("Migrating from: $from to $to");
        if (from <= 9) {
          await migrator.createTable($AppSettingsTable(database));
        }
        if (from <= 10) {
          await migrator.alterTable(TableMigration(budgets));
          await migrator.alterTable(TableMigration(categories));
          await migrator.alterTable(TableMigration(wallets));
        }
        if (from <= 12) {
          await migrator.addColumn(
              transactions, transactions.createdAnotherFutureTransaction);
        }
        if (from <= 13) {
          await migrator.createTable($ScannerTemplatesTable(database));
        }
        if (from <= 14) {
          await migrator.addColumn(
              transactions, transactions.transactionOwnerEmail);
          await migrator.addColumn(transactions, transactions.sharedKey);
          await migrator.addColumn(scannerTemplates, scannerTemplates.ignore);
          // await migrator.addColumn(categories, categories.sharedKey);
          // await migrator.addColumn(
          //     transactions, transactions.dateTimeCreated);
        }
        if (from <= 15) {
          // await migrator.addColumn(categories, categories.sharedOwnerMember);
          // await migrator.addColumn(categories, categories.sharedDateUpdated);
        }
        if (from <= 19) {
          await migrator.addColumn(transactions, transactions.sharedStatus);
        }
        if (from <= 20) {
          await migrator.addColumn(
              transactions, transactions.sharedDateUpdated);
          // await migrator.addColumn(budgets, budgets.sharedTransactionsShow);
        }
        if (from <= 21) {
          await migrator.addColumn(
              transactions, transactions.transactionOriginalOwnerEmail);
          // await migrator.addColumn(categories, categories.sharedMembers);
        }
        if (from <= 21) {
          await migrator.addColumn(wallets, wallets.currency);
        }
        if (from <= 23) {
          await migrator.addColumn(budgets, budgets.sharedKey);
          await migrator.addColumn(budgets, budgets.sharedOwnerMember);
          await migrator.addColumn(budgets, budgets.sharedDateUpdated);
          await migrator.addColumn(budgets, budgets.sharedMembers);
          await migrator.addColumn(
              transactions, transactions.sharedReferenceBudgetPk);
          await migrator.addColumn(transactions, transactions.sharedOldKey);
          await migrator.addColumn(categories, categories.methodAdded);
        }
        if (from <= 24) {
          try {
            await migrator.addColumn(budgets, budgets.sharedAllMembersEver);
          } catch (e) {
            print(e.toString);
          }
        }
        if (from <= 25) {
          try {
            await migrator.addColumn(budgets, budgets.addedTransactionsOnly);
          } catch (e) {
            print(e.toString);
          }
        }
        if (from <= 26) {
          try {
            await migrator.addColumn(
                transactions, transactions.upcomingTransactionNotification);
          } catch (e) {
            print(e.toString);
          }
        }
        if (from <= 27) {
          await migrator.createTable($CategoryBudgetLimitsTable(database));
        }
        if (from <= 28) {
          try {
            await migrator.addColumn(budgets, budgets.budgetTransactionFilters);
          } catch (e) {
            print(e.toString);
          }
          try {
            await migrator.addColumn(budgets, budgets.memberTransactionFilters);
          } catch (e) {
            print(e.toString);
          }
        }
        if (from <= 29) {
          try {
            await migrator.addColumn(budgets, budgets.dateTimeModified);
          } catch (e) {
            print(e.toString);
          }
          await migrator.alterTable(TableMigration(budgets));
        }
        if (from <= 30) {
          try {
            await migrator.addColumn(wallets, wallets.dateTimeModified);
          } catch (e) {
            print(e.toString);
          }
          try {
            await migrator.addColumn(
                transactions, transactions.dateTimeModified);
          } catch (e) {
            print(e.toString);
          }
          try {
            await migrator.addColumn(categories, categories.dateTimeModified);
          } catch (e) {
            print(e.toString);
          }
          try {
            await migrator.addColumn(
                categoryBudgetLimits, categoryBudgetLimits.dateTimeModified);
          } catch (e) {
            print(e.toString);
          }
          try {
            await migrator.addColumn(
                associatedTitles, associatedTitles.dateTimeModified);
          } catch (e) {
            print(e.toString);
          }
          try {
            await migrator.addColumn(budgets, budgets.dateTimeModified);
          } catch (e) {
            print(e.toString);
          }
          try {
            await migrator.addColumn(
                scannerTemplates, scannerTemplates.dateTimeModified);
          } catch (e) {
            print(e.toString);
          }
          // await migrator.addColumn(labels, labels.dateTimeModified);
        }
        if (from <= 31) {
          await migrator.alterTable(TableMigration(budgets));
        }
        if (from <= 32) {
          await migrator.createTable($DeleteLogsTable(database));
          await migrator.alterTable(TableMigration(categories));
          await migrator.alterTable(TableMigration(transactions));
          await migrator.deleteTable("Labels");
        }
        await migrator.runMigrationSteps(
          from: from,
          to: to,
          steps: migrationSteps(
            from33To34: (m, schema) async {
              await m.addColumn(schema.wallets, schema.wallets.decimals);
            },
            from34To35: (m, schema) async {
              await m.addColumn(
                  schema.budgets, schema.budgets.isAbsoluteSpendingLimit);
            },
            from35To36: (m, schema) async {
              await m.alterTable(TableMigration(schema.transactions));
            },
            from36To37: (m, schema) async {
              await m.alterTable(
                TableMigration(schema.deleteLogs, columnTransformer: {
                  schema.deleteLogs.deleteLogPk:
                      schema.deleteLogs.deleteLogPk.cast<String>(),
                  schema.deleteLogs.entryPk:
                      schema.deleteLogs.entryPk.cast<String>(),
                }),
              );
              await m.alterTable(
                TableMigration(schema.wallets, columnTransformer: {
                  schema.wallets.walletPk:
                      schema.wallets.walletPk.cast<String>(),
                }),
              );
              await m.alterTable(
                TableMigration(schema.transactions, columnTransformer: {
                  schema.transactions.transactionPk:
                      schema.transactions.transactionPk.cast<String>(),
                  schema.transactions.categoryFk:
                      schema.transactions.categoryFk.cast<String>(),
                  schema.transactions.walletFk:
                      schema.transactions.walletFk.cast<String>(),
                  schema.transactions.sharedReferenceBudgetPk: schema
                      .transactions.sharedReferenceBudgetPk
                      .cast<String>(),
                }),
              );
              await m.alterTable(
                TableMigration(schema.categories, columnTransformer: {
                  schema.categories.categoryPk:
                      schema.categories.categoryPk.cast<String>(),
                }),
              );
              await m.alterTable(
                TableMigration(schema.categoryBudgetLimits, columnTransformer: {
                  schema.categoryBudgetLimits.categoryLimitPk: schema
                      .categoryBudgetLimits.categoryLimitPk
                      .cast<String>(),
                  schema.categoryBudgetLimits.categoryFk:
                      schema.categoryBudgetLimits.categoryFk.cast<String>(),
                  schema.categoryBudgetLimits.budgetFk:
                      schema.categoryBudgetLimits.budgetFk.cast<String>(),
                }),
              );
              await m.alterTable(
                TableMigration(schema.associatedTitles, columnTransformer: {
                  schema.associatedTitles.associatedTitlePk:
                      schema.associatedTitles.associatedTitlePk.cast<String>(),
                  schema.associatedTitles.categoryFk:
                      schema.associatedTitles.categoryFk.cast<String>(),
                }),
              );
              await m.alterTable(
                TableMigration(schema.budgets, columnTransformer: {
                  schema.budgets.budgetPk:
                      schema.budgets.budgetPk.cast<String>(),
                  schema.budgets.walletFk:
                      schema.budgets.walletFk.cast<String>(),
                }),
              );
              await m.alterTable(
                TableMigration(schema.scannerTemplates, columnTransformer: {
                  schema.scannerTemplates.scannerTemplatePk:
                      schema.scannerTemplates.scannerTemplatePk.cast<String>(),
                  schema.scannerTemplates.defaultCategoryFk:
                      schema.scannerTemplates.defaultCategoryFk.cast<String>(),
                  schema.scannerTemplates.walletFk:
                      schema.scannerTemplates.walletFk.cast<String>(),
                }),
              );
            },
            from37To38: (m, schema) async {
              print("37 to 38");
              try {
                await m.addColumn(
                    schema.transactions, schema.transactions.originalDateDue);
              } catch (e) {
                print(
                    "Migration Error: Error creating column originalDateDue $e");
              }
            },
            from38To39: (m, schema) async {
              print("38 to 39");
              // We should try and catch for upgrades - why?
              // If a user imports a backup from a newer schema when they are on an older
              // App version, it will import correctly. However, when they do update the app
              // The migrator will run and it will error out!
              try {
                await m.addColumn(
                    schema.categories, schema.categories.emojiIconName);
              } catch (e) {
                print("Migration Error: Error creating column emojiIconName $e");
              }
            },
            from39To40: (m, schema) async {
              print("39 to 40");
              try {
                await m.addColumn(
                    schema.transactions, schema.transactions.objectiveFk);
              } catch (e) {
                print("Migration Error: Error creating column objectiveFk $e");
              }
              try {
                await migrator.createTable($ObjectivesTable(database));
              } catch (e) {
                print("Migration Error: Error creating table ObjectivesTable $e");
              }
            },
            from40To41: (m, schema) async {
              print("40 to 41");
              try {
                await m.addColumn(
                    schema.budgets, schema.budgets.categoryFksExclude);
              } catch (e) {
                print(
                    "Migration Error: Error creating column categoryFksExclude $e");
              }
              try {
                await m.alterTable(TableMigration(budgets));
              } catch (e) {
                print("Migration Error: Error deleting includeAllCategories $e");
              }
              try {
                List<Budget> allBudgets = await getAllBudgets();
                List<Budget> budgetsInserting = [];
                for (Budget budget in allBudgets) {
                  if (budget.budgetTransactionFilters == null &&
                      budget.addedTransactionsOnly == false) {
                    budgetsInserting.add(budget.copyWith(
                        budgetTransactionFilters: const Value([
                      BudgetTransactionFilters.defaultBudgetTransactionFilters
                    ])));
                  }
                }
                await updateBatchBudgetsOnly(budgetsInserting);
              } catch (e) {
                print(
                    "Migration Error: Error upgrading transaction filters default for budgets $e");
              }
            },
            from41To42: (m, schema) async {
              print("41 to 42");
              try {
                await m.addColumn(
                    schema.categories, schema.categories.mainCategoryPk);
              } catch (e) {
                print("Migration Error: Error creating column mainCategoryPk $e");
              }
              try {
                await m.addColumn(
                    schema.wallets, schema.wallets.homePageWidgetDisplay);
              } catch (e) {
                print(
                    "Migration Error: Error creating column homePageWidgetDisplay $e");
              }
              try {
                await m.addColumn(
                    schema.transactions, schema.transactions.subCategoryFk);
              } catch (e) {
                print("Migration Error: Error creating column subCategoryFk $e");
              }
              // Also see beforeOpen
              // We modify the entries of homePageWidgetDisplay of wallet entries after this migration
              // Since this code prevents the other migrations from running after, and it existed before,
              // the budgetFksExclude in 42to43 may have not run properly...
              // Therefore we also have code to check if this was properly created in beforeOpen
            },
            from42To43: (m, schema) async {
              print("42 to 43");
              try {
                await m.addColumn(
                    schema.transactions, schema.transactions.budgetFksExclude);
              } catch (e) {
                print(
                    "Migration Error: Error creating column budgetFksExclude $e");
              }
            },
            from43To44: (m, schema) async {
              print("43 to 44");
              try {
                await m.addColumn(
                    schema.transactions, schema.transactions.endDate);
              } catch (e) {
                print(
                    "Migration Error: Error creating column transactions.endDate$e");
              }
              try {
                await m.addColumn(schema.objectives, schema.objectives.endDate);
              } catch (e) {
                print(
                    "Migration Error: Error creating column objectives.endDate $e");
              }
            },
            from44To45: (m, schema) async {
              print("44 to 45");
              try {
                await m.addColumn(schema.budgets, schema.budgets.walletFks);
              } catch (e) {
                print(
                    "Migration Error: Error creating column budgets.walletFks$e");
              }
              try {
                await m.addColumn(schema.budgets, schema.budgets.income);
              } catch (e) {
                print("Migration Error: Error creating column budgets.income $e");
              }
              try {
                await m.addColumn(
                    schema.objectives, schema.objectives.walletFk);
              } catch (e) {
                print(
                    "Migration Error: Error creating column objectives.walletFk $e");
              }
              try {
                await m.addColumn(schema.categoryBudgetLimits,
                    schema.categoryBudgetLimits.walletFk);
              } catch (e) {
                print(
                    "Migration Error: Error creating column categoryBudgetLimits.walletFk $e");
              }
            },
            from45To46: (m, schema) async {
              try {
                await m.addColumn(schema.transactions,
                    schema.transactions.pairedTransactionFk);
              } catch (e) {
                print(
                    "Migration Error: Error creating column transactions.pairedTransactionFk $e");
              }
              try {
                await m.addColumn(
                    schema.transactions, schema.transactions.objectiveLoanFk);
              } catch (e) {
                print(
                    "Migration Error: Error creating column transactions.objectiveLoanFk $e");
              }
              try {
                await m.addColumn(
                    schema.wallets, schema.wallets.currencyFormat);
              } catch (e) {
                print(
                    "Migration Error: Error creating column wallets.currencyFormat $e");
              }
              try {
                await m.addColumn(schema.budgets, schema.budgets.archived);
              } catch (e) {
                print(
                    "Migration Error: Error creating column budgets.archived $e");
              }
              try {
                await m.addColumn(
                    schema.objectives, schema.objectives.archived);
              } catch (e) {
                print(
                    "Migration Error: Error creating column objectives.archived $e");
              }
              try {
                await m.addColumn(schema.objectives, schema.objectives.type);
              } catch (e) {
                print(
                    "Migration Error: Error creating column objectives.type $e");
              }
            },
            from46To48: (m, schema) async {
              try {
                await m.createTable(schema.tags);
              } catch (e) {
                print("Migration Error: Error creating table tags $e");
              }
              try {
                await m.createTable(schema.transactionToTagLinks);
              } catch (e) {
                print(
                    "Migration Error: Error creating table transactionToTagLinks $e");
              }
              try {
                await m.addColumn(schema.wallets, schema.wallets.archived);
              } catch (e) {
                print(
                    "Migration Error: Error creating column wallets.archived $e");
              }
              try {
                await m.addColumn(schema.wallets, schema.wallets.emojiIconName);
              } catch (e) {
                print(
                    "Migration Error: Error creating column wallets.emojiIconName $e");
              }
              try {
                await m.addColumn(
                    schema.categories, schema.categories.archived);
              } catch (e) {
                print(
                    "Migration Error: Error creating column categories.archived $e");
              }
              try {
                await m.addColumn(
                    schema.associatedTitles, schema.associatedTitles.archived);
              } catch (e) {
                print(
                    "Migration Error: Error creating column associatedTitles.archived $e");
              }
              try {
                await m.addColumn(
                    schema.scannerTemplates, schema.scannerTemplates.defaultTitle);
              } catch (e) {
                print(
                    "Migration Error: Error creating column scannerTemplates.defaultTitle $e");
              }
            },
            from48To49: (m, schema) async {
              const List<String> indexStatements = [
                'CREATE INDEX IF NOT EXISTS transactions_wallet_date_totals ON transactions (wallet_fk, date_created, paid, amount, category_fk, sub_category_fk, income, type, skip_paid, objective_fk, objective_loan_fk, shared_reference_budget_pk, transaction_pk)',
                'CREATE INDEX IF NOT EXISTS transactions_date_wallet_totals ON transactions (date_created, wallet_fk, paid, amount, category_fk, sub_category_fk, income, type, skip_paid, objective_fk, objective_loan_fk, shared_reference_budget_pk, transaction_pk)',
                'CREATE INDEX IF NOT EXISTS transactions_category_date ON transactions (category_fk, date_created)',
                'CREATE INDEX IF NOT EXISTS transactions_subcategory_date ON transactions (sub_category_fk, date_created)',
                'CREATE INDEX IF NOT EXISTS transactions_date_time_modified ON transactions (date_time_modified)',
              ];
              for (final sql in indexStatements) {
                try {
                  await customStatement(sql);
                } catch (e) {
                  print("Migration Error: Error creating index ($sql): $e");
                }
              }
            },
          ),
        );
      },
      beforeOpen: (details) async {
        // This code exists because migration 42to43 may have not run correctly...
        // See explanation in 41to42
        try {
          final m = createMigrator();
          await m.addColumn(transactions, transactions.budgetFksExclude);
          print("Migration successfully fixed budgetFksExclude");
        } catch (e) {
          // The column already existed
        }

        if (details.hadUpgrade && details.versionBefore != null) {
          print(
              "Migration Version Before: ${details.versionBefore}");
          print("Migration Version After: ${details.versionNow}");

          if (details.versionBefore! < 42) {
            // Migration 41to42
            print(
                "Migration updating wallet homePageWidgetDisplay entries to default values");
            try {
              List<TransactionWallet> allWallets = await getAllWallets();
              List<TransactionWallet> walletsInserting = [];
              for (TransactionWallet wallet in allWallets) {
                walletsInserting.add(wallet.copyWith(
                    homePageWidgetDisplay:
                        Value(defaultWalletHomePageWidgetDisplay)));
              }
              await updateBatchWalletsOnly(walletsInserting);
            } catch (e) {
              print(
                  "Migration Error: Error upgrading home page widget display default for wallets $e");
            }
          }
          if (details.versionBefore! < 45) {
            // Migration 44to45
            print(
                "Migration updating wallet objectives.walletFk to current wallet");
            try {
              List<Objective> allObjectives =
                  await getAllObjectivesWithoutType();
              List<Objective> objectivesInserting = [];
              for (Objective objective in allObjectives) {
                objectivesInserting.add(objective.copyWith(
                    walletFk: appStateSettings["selectedWalletPk"]));
              }
              await updateBatchObjectivesOnly(objectivesInserting);
            } catch (e) {
              print(
                  "Migration Error: Error upgrading objectives.walletFk to current wallet $e");
            }

            print(
                "Migration updating wallet budget.walletFk to current wallet");
            try {
              List<Budget> allBudgets = await getAllBudgets();
              List<Budget> budgetsInserting = [];
              for (Budget budget in allBudgets) {
                budgetsInserting.add(budget.copyWith(
                    walletFk: appStateSettings["selectedWalletPk"]));
              }
              await updateBatchBudgetsOnly(budgetsInserting);
            } catch (e) {
              print(
                  "Migration Error: Error upgrading objectives.walletFk to current wallet $e");
            }

            print(
                "Migration updating wallet categoryBudgetLimits.walletFk to current wallet");
            try {
              List<CategoryBudgetLimit> allCategoryBudgetLimits =
                  await getAllCategorySpendingLimits();
              List<CategoryBudgetLimit> categoryBudgetLimitsInserting = [];
              for (CategoryBudgetLimit categoryBudgetLimit
                  in allCategoryBudgetLimits) {
                categoryBudgetLimitsInserting.add(categoryBudgetLimit.copyWith(
                    walletFk: appStateSettings["selectedWalletPk"]));
              }
              await updateBatchCategoryLimitsOnly(
                  categoryBudgetLimitsInserting);
            } catch (e) {
              print(
                  "Migration Error: Error upgrading objectives.walletFk to current wallet $e");
            }
          }
        }
      },
    );
  }
}
