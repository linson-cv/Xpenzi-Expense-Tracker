import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/struct/initializeNotifications.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/selectAmount.dart';
import 'package:budget/widgets/selectedTransactionsAppBar.dart';
import 'package:budget/widgets/transactionEntry/transactionLabel.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:provider/provider.dart';

Future<Transaction?> createNewSubscriptionTransaction(
    BuildContext context, Transaction transaction,
    {String? closelyRelatedPairedTransactionFk,
    bool showSnackbar = true}) async {
  if (transaction.createdAnotherFutureTransaction == false) {
    if (transaction.type == TransactionSpecialType.subscription ||
        transaction.type == TransactionSpecialType.repetitive) {
      int yearOffset = 0;
      int monthOffset = 0;
      int dayOffset = 0;
      if (transaction.reoccurrence == BudgetReoccurence.yearly) {
        yearOffset = transaction.periodLength ?? 0;
      } else if (transaction.reoccurrence == BudgetReoccurence.monthly) {
        monthOffset = transaction.periodLength ?? 0;
      } else if (transaction.reoccurrence == BudgetReoccurence.weekly) {
        dayOffset = (transaction.periodLength ?? 0) * 7;
      } else if (transaction.reoccurrence == BudgetReoccurence.daily) {
        dayOffset = transaction.periodLength ?? 0;
      }
      DateTime newDate = DateTime(
        transaction.dateCreated.year + yearOffset,
        transaction.dateCreated.month + monthOffset,
        transaction.dateCreated.day + dayOffset,
        transaction.dateCreated.hour,
        transaction.dateCreated.minute,
        transaction.dateCreated.second,
        transaction.dateCreated.millisecond,
      );

      // After end date
      if (transaction.endDate != null &&
          transaction.endDate!.isBefore(newDate)) {
        String transactionName = await getTransactionLabel(transaction);
        openSnackbar(
          SnackbarMessage(
            title: "end-date-reached".tr(),
            description: "${"for".tr().capitalizeFirst} $transactionName",
            icon: appStateSettings["outlinedIcons"]
                ? Icons.event_available_outlined
                : Icons.event_available_rounded,
          ),
        );
        return null;
      }

      //Goal reached
      if (transaction.objectiveFk != null && transaction.endDate == null) {
        Objective objective =
            await database.getObjectiveInstance(transaction.objectiveFk!);
        double? totalSpentOfObjective = await database.getTotalTowardsObjective(
            Provider.of<AllWallets>(context, listen: false),
            transaction.objectiveFk!,
            objective.type);

        bool willBeOverObjective = (totalSpentOfObjective ?? 0) >=
            (objective.amount * (objective.income ? 1 : -1));

        if (objective.income == false) {
          willBeOverObjective = !willBeOverObjective;
        }

        if ((totalSpentOfObjective ?? 0) ==
            (objective.amount * (objective.income ? 1 : -1))) {
          willBeOverObjective = true;
        }

        if (willBeOverObjective) {
          openSnackbar(
            SnackbarMessage(
              title: "goal-reached".tr(),
              description: "${"for".tr().capitalizeFirst} ${objective.name}",
              icon: appStateSettings["outlinedIcons"]
                  ? Icons.event_available_outlined
                  : Icons.event_available_rounded,
            ),
          );
          return null;
        }
      }

      Transaction newTransaction = transaction.copyWith(
        paid: false,
        transactionPk: updatePredictableKey(transaction.transactionPk),
        dateCreated: newDate,
        createdAnotherFutureTransaction: const Value(false),
        pairedTransactionFk: closelyRelatedPairedTransactionFk != null
            ? Value(updatePredictableKey(closelyRelatedPairedTransactionFk))
            : const Value(null),
      );
      await database.createOrUpdateTransaction(insert: false, newTransaction);
      if (showSnackbar) {
        String transactionName = await getTransactionLabel(transaction);
        openSnackbar(
          SnackbarMessage(
            title:
                "${transaction.income ? "deposited".tr() : "paid".tr()}: $transactionName",
            description:
                "${"created-new-for".tr()} ${getWordedDateShort(newDate, lowerCaseTodayTomorrow: true)}",
            icon: appStateSettings["outlinedIcons"]
                ? Icons.event_repeat_outlined
                : Icons.event_repeat_rounded,
            onTap: () {
              pushRoute(
                context,
                AddTransactionPage(
                  transaction: newTransaction,
                  routesToPopAfterDelete: RoutesToPopAfterDelete.One,
                ),
              );
            },
          ),
        );
      }
      return newTransaction;
    }
  }
  return null;
}

int? countTransactionOccurrences({
  required TransactionSpecialType? type,
  required BudgetReoccurence? reoccurrence,
  required int? periodLength,
  required DateTime dateCreated,
  required DateTime? endDate,
}) {
  if (type != TransactionSpecialType.subscription &&
      type != TransactionSpecialType.repetitive) {
    return null;
  }
  if (endDate == null ||
      reoccurrence == null ||
      reoccurrence == BudgetReoccurence.custom ||
      periodLength == null) {
    return null;
  }

  int yearOffset = 0;
  int monthOffset = 0;
  int dayOffset = 0;

  if (reoccurrence == BudgetReoccurence.yearly) {
    yearOffset = periodLength;
  } else if (reoccurrence == BudgetReoccurence.monthly) {
    monthOffset = periodLength;
  } else if (reoccurrence == BudgetReoccurence.weekly) {
    dayOffset = periodLength * 7;
  } else if (reoccurrence == BudgetReoccurence.daily) {
    dayOffset = periodLength;
  }

  DateTime currentDate = dateCreated;

  int occurrenceCount = 0;

  while (!endDate.isBefore(currentDate)) {
    occurrenceCount++;

    currentDate = DateTime(
      currentDate.year + yearOffset,
      currentDate.month + monthOffset,
      currentDate.day + dayOffset,
      currentDate.hour,
      currentDate.minute,
      currentDate.second,
      currentDate.millisecond,
    );

    if (endDate.isBefore(currentDate)) {
      break;
    } else if (occurrenceCount > 999) {
      return null;
    }
  }

  return occurrenceCount;
}

// We create a predictable key when a new repeat transaction is made
// So that when we sync, if the sync client syncs later but it was already automatically marked as paid
// It won't create a new entry (with a random key), it will just replace the entry that we predictably created
// with this key algorithm
// t.l.d.r: it prevents transactions from being duplicated with syncing and auto payments
String updatePredictableKey(String originalKey) {
  if (originalKey.contains("::predict::")) {
    try {
      List<String> parts = originalKey.split("::predict::");
      int currentNumber = int.parse(parts[1]);
      int newNumber = currentNumber + 1;

      return "${parts[0]}::predict::$newNumber";
    } catch (e) {
      print("Error creating predictable key! $e");
      return uuid.v4();
    }
  } else {
    return "$originalKey::predict::1";
  }
}

String _buildRepeatsLeftLabel(Transaction transaction) {
  int? numberRepeats = transaction.createdAnotherFutureTransaction == true
      ? null
      : countTransactionOccurrences(
          type: transaction.type,
          reoccurrence: transaction.reoccurrence,
          periodLength: transaction.periodLength,
          dateCreated: transaction.dateCreated,
          endDate: transaction.endDate,
        );
  if (numberRepeats == null) return "";
  return "\n× $numberRepeats ${"remain".tr()} ${"until".tr()} ${getWordedDateShort(transaction.endDate ?? DateTime.now(),
          includeYear: transaction.endDate?.year != DateTime.now().year)}";
}

Future openPayPopup(
  BuildContext context,
  Transaction transaction, {
  Function? runBefore,
}) async {
  String transactionName = await getTransactionLabel(transaction);
  final String repeatsLeftLabel = _buildRepeatsLeftLabel(transaction);
  return await openPopup(
    context,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.check_circle_outlined
        : Icons.check_circle_rounded,
    title: "${transaction.income ? "deposit".tr() : "pay".tr()}?",
    subtitle: transactionName,
    description: (transaction.income
            ? "deposit-description".tr()
            : "pay-description".tr()) +
        repeatsLeftLabel,
    onCancelLabel: "cancel".tr(),
    onCancel: () {
      popRoute(context, false);
    },
    onSubmitLabel: transaction.income ? "deposit".tr() : "pay".tr(),
    onSubmit: () async {
      if (runBefore != null) await runBefore();
      //double amount = transaction.amount;
      // if (transaction.amount == 0) {
      //   amount = await openBottomSheet(
      //     context,
      //     fullSnap: true,
      //     PopupFramework(
      //       title: "enter-amount".tr(),
      //       underTitleSpace: false,
      //       child: SelectAmount(
      //         setSelectedAmount: (_, __) {},
      //         nextLabel: "set-amount".tr(),
      //         popWithAmount: true,
      //       ),
      //     ),
      //   );
      //   amount = amount.abs() * (transaction.income ? 1 : -1);
      // }
      popRoute(context);
      await markAsPaid(
        transaction: transaction,
      );
    },
  );
}

Future openSkipPopup(
  BuildContext context,
  Transaction transaction, {
  Function? runBefore,
}) async {
  String transactionName = await getTransactionLabel(transaction);
  final String repeatsLeftLabel = _buildRepeatsLeftLabel(transaction);
  final bool isRecurring =
      transaction.type == TransactionSpecialType.subscription ||
          transaction.type == TransactionSpecialType.repetitive;
  return await openPopup(
    context,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.skip_next_outlined
        : Icons.skip_next_rounded,
    title: "${"skip".tr().capitalizeFirst}?",
    subtitle: transactionName,
    description: (isRecurring
            ? "Skip this scheduled occurrence without recording a payment and move to the next cycle."
            : "Skip this scheduled occurrence without recording a payment.") +
        repeatsLeftLabel,
    onCancelLabel: "cancel".tr(),
    onCancel: () {
      popRoute(context, false);
    },
    onSubmitLabel: "skip".tr().capitalizeFirst,
    onSubmit: () async {
      if (runBefore != null) await runBefore();
      popRoute(context);
      await markAsSkipped(
        transaction: transaction,
      );
    },
  );
}

Future _undoScheduledAction({
  required Transaction originalTransaction,
  Transaction? pairedTransaction,
  Transaction? createdNextTransaction,
}) async {
  if (createdNextTransaction != null) {
    await database.deleteTransaction(createdNextTransaction.transactionPk);
    if (createdNextTransaction.pairedTransactionFk != null) {
      await database
          .deleteTransaction(createdNextTransaction.pairedTransactionFk!);
    }
  }
  await database.createOrUpdateTransaction(originalTransaction);
  if (pairedTransaction != null) {
    await database.createOrUpdateTransaction(pairedTransaction);
  }
  if (navigatorKey.currentContext != null) {
    await setUpcomingNotifications(navigatorKey.currentContext!);
  }
}

Future markAsPaid({
  required Transaction transaction,
  // Avoid infinite recursion
  bool updatingCloselyRelated = false,
}) async {
  Transaction? closelyRelatedTransferCorrectionTransaction;
  String? closelyRelatedPairedTransactionFk;
  if (updatingCloselyRelated == false && transaction.categoryFk == "0") {
    closelyRelatedTransferCorrectionTransaction = await database
        .getCloselyRelatedBalanceCorrectionTransaction(transaction);
    if (closelyRelatedTransferCorrectionTransaction != null) {
      await markAsPaid(
        transaction: closelyRelatedTransferCorrectionTransaction,
        updatingCloselyRelated: true,
      );
      closelyRelatedPairedTransactionFk =
          closelyRelatedTransferCorrectionTransaction.transactionPk;
    }
  }
  Transaction transactionNew = transaction.copyWith(
    paid: true,
    dateCreated:
        appStateSettings["markAsPaidOnOriginalDay"] ? null : DateTime.now(),
    createdAnotherFutureTransaction: const Value(true),
    originalDateDue: Value(transaction.dateCreated),
  );
  await database.createOrUpdateTransaction(transactionNew);
  final Transaction? createdNext = await createNewSubscriptionTransaction(
    navigatorKey.currentContext!,
    transaction,
    closelyRelatedPairedTransactionFk: closelyRelatedPairedTransactionFk,
    showSnackbar: false,
  );
  await setUpcomingNotifications(navigatorKey.currentContext!);

  if (!updatingCloselyRelated) {
    final String transactionName = await getTransactionLabel(transaction);
    final String actionWord =
        transaction.income ? "deposited".tr() : "paid".tr();
    openSnackbar(
      SnackbarMessage(
        title: "$actionWord: $transactionName",
        description: createdNext != null
            ? "${"created-new-for".tr()} ${getWordedDateShort(createdNext.dateCreated, lowerCaseTodayTomorrow: true)}"
            : null,
        icon: appStateSettings["outlinedIcons"]
            ? Icons.check_circle_outlined
            : Icons.check_circle_rounded,
        actionLabel: "Undo",
        onAction: () => _undoScheduledAction(
          originalTransaction: transaction,
          pairedTransaction: closelyRelatedTransferCorrectionTransaction,
          createdNextTransaction: createdNext,
        ),
      ),
    );
  }
}

Future markAsSkipped({
  required Transaction transaction,
  // Avoid infinite recursion
  bool updatingCloselyRelated = false,
}) async {
  Transaction? closelyRelatedTransferCorrectionTransaction;
  String? closelyRelatedPairedTransactionFk;
  if (updatingCloselyRelated == false && transaction.categoryFk == "0") {
    closelyRelatedTransferCorrectionTransaction = await database
        .getCloselyRelatedBalanceCorrectionTransaction(transaction);
    if (closelyRelatedTransferCorrectionTransaction != null) {
      await markAsSkipped(
        transaction: closelyRelatedTransferCorrectionTransaction,
        updatingCloselyRelated: true,
      );
      closelyRelatedPairedTransactionFk =
          closelyRelatedTransferCorrectionTransaction.transactionPk;
    }
  }
  Transaction transactionNew = transaction.copyWith(
    skipPaid: true,
    dateCreated: DateTime.now(),
    createdAnotherFutureTransaction: const Value(true),
  );
  await database.createOrUpdateTransaction(transactionNew);
  final Transaction? createdNext = await createNewSubscriptionTransaction(
    navigatorKey.currentContext!,
    transaction,
    closelyRelatedPairedTransactionFk: closelyRelatedPairedTransactionFk,
    showSnackbar: false,
  );
  await setUpcomingNotifications(navigatorKey.currentContext!);

  if (!updatingCloselyRelated) {
    final String transactionName = await getTransactionLabel(transaction);
    openSnackbar(
      SnackbarMessage(
        title: "${"skipped".tr()}: $transactionName",
        description: createdNext != null
            ? "${"created-new-for".tr()} ${getWordedDateShort(createdNext.dateCreated, lowerCaseTodayTomorrow: true)}"
            : null,
        icon: appStateSettings["outlinedIcons"]
            ? Icons.skip_next_outlined
            : Icons.skip_next_rounded,
        actionLabel: "Undo",
        onAction: () => _undoScheduledAction(
          originalTransaction: transaction,
          pairedTransaction: closelyRelatedTransferCorrectionTransaction,
          createdNextTransaction: createdNext,
        ),
      ),
    );
  }
}

Future openPayDebtCreditPopup(
  BuildContext context,
  Transaction transaction, {
  Function? runBefore,
}) async {
  String transactionName = await getTransactionLabel(transaction);
  return await openPopup(
    context,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.check_circle_outlined
        : Icons.check_circle_rounded,
    title: "${transaction.type == TransactionSpecialType.credit
            ? "collect".tr()
            : transaction.type == TransactionSpecialType.debt
                ? "settled".tr()
                : ""}?",
    subtitle: transactionName,
    description: transaction.type == TransactionSpecialType.credit
        ? "collect-description".tr()
        : transaction.type == TransactionSpecialType.debt
            ? "settle-description".tr()
            : "",
    onCancelLabel: "cancel".tr(),
    onCancel: () {
      popRoute(context, false);
    },
    onSubmitLabel: transaction.type == TransactionSpecialType.credit
        ? "collect-all".tr()
        : transaction.type == TransactionSpecialType.debt
            ? "settle-all".tr()
            : "",
    onSubmit: () async {
      if (runBefore != null) await runBefore();
      Transaction transactionNew = transaction.copyWith(
        //we don't want it to count towards the total - net is zero now
        paid: false,
      );
      popRoute(context, true);
      await database.createOrUpdateTransaction(transactionNew);

      // Make a separate transaction for one time loan collections... something like below?
      // Transaction transactionNew = transaction.copyWith(
      //   //we don't want it to count towards the total - net is zero now
      //   dateCreated: DateTime.now(),
      //   income: !transaction.income,
      //   pairedTransactionFk: Value(transaction.transactionPk),
      // );
      // popRoute(context, true);
      // await database.createOrUpdateTransaction(transactionNew, insert: true);
    },
    onExtraLabel2: transaction.type == TransactionSpecialType.credit
        ? "partially-collect".tr()
        : transaction.type == TransactionSpecialType.debt
            ? "partially-settle".tr()
            : "",
    onExtra2: () async {
      double selectedAmount = transaction.amount.abs();
      String selectedWalletFk = transaction.walletFk;

      dynamic result = await openBottomSheet(
        context,
        fullSnap: true,
        PopupFramework(
          title: transaction.type == TransactionSpecialType.credit
              ? "amount-collected".tr()
              : transaction.type == TransactionSpecialType.debt
                  ? "amount-settled".tr()
                  : "",
          hasPadding: false,
          underTitleSpace: false,
          child: SelectAmount(
            amountPassed: selectedAmount.toString(),
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
            onlyShowCurrencyIcon: true,
            selectedWalletPk: selectedWalletFk,
            walletPkForCurrency: selectedWalletFk,
            setSelectedWalletPk: (walletFk) {
              selectedWalletFk = walletFk;
            },
            allowZero: true,
            allDecimals: true,
            convertToMoney: true,
            setSelectedAmount: (amount, __) {
              selectedAmount = amount;
            },
            next: () {
              popRoute(context, true);
            },
            nextLabel: "set-amount".tr(),
            currencyKey: null,
            enableWalletPicker: true,
          ),
        ),
      );
      if (selectedAmount == 0 || result != true) return;

      popRoute(context, true);

      TransactionCategory category =
          await database.getCategory(transaction.categoryFk).$2;
      String transactionLabel = getTransactionLabelSync(transaction, category);
      int numberOfObjectives = (await database.getTotalCountOfObjectives(
              objectiveType: ObjectiveType.loan))[0] ??
          0;
      // Invert the amount, because the objective is of opposite polarity of the current transaction
      // Borrowed is considered positive
      // Lent is considered negative
      int? rowId = await database.createOrUpdateObjective(
        Objective(
          amount: 0,
          income: !transaction.income,
          objectivePk: "-1",
          name: transactionLabel,
          order: numberOfObjectives,
          dateCreated: transaction.dateCreated,
          pinned: false,
          walletFk: transaction.walletFk,
          iconName: category.iconName,
          emojiIconName: category.emojiIconName,
          colour: category.colour,
          type: ObjectiveType.loan,
          archived: false,
        ),
        insert: true,
      );
      final Objective objectiveJustAdded =
          await database.getObjectiveFromRowId(rowId);
      // Set up the initial amount
      await database.createOrUpdateTransaction(
        transaction.copyWith(
          type: const Value(null),
          objectiveLoanFk: Value(objectiveJustAdded.objectivePk),
          amount: transaction.amount,
          name: "initial-record".tr(),
        ),
      );
      // Add the first payment/record
      // Inverse polarity!
      await database.createOrUpdateTransaction(
        transaction.copyWith(
          type: const Value(null),
          objectiveLoanFk: Value(objectiveJustAdded.objectivePk),
          income: !transaction.income,
          amount: selectedAmount * (!transaction.income ? 1 : -1),
          dateCreated: DateTime.now(),
          walletFk: selectedWalletFk,
        ),
        insert: true,
      );
    },
  );
}

Future openRemoveSkipPopup(
  BuildContext context,
  Transaction transaction, {
  Function? runBefore,
}) async {
  String transactionName = await getTransactionLabel(transaction);
  return await openPopup(
    context,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.unpublished_outlined
        : Icons.unpublished_rounded,
    title: "${"remove-skip".tr()}?",
    subtitle: transactionName,
    description: "remove-skip-description".tr(),
    onCancelLabel: "cancel".tr(),
    onCancel: () {
      popRoute(context, false);
    },
    onSubmitLabel: "remove".tr(),
    onSubmit: () async {
      if (runBefore != null) await runBefore();

      Transaction transactionNew = transaction.copyWith(skipPaid: false);
      popRoute(context, true);
      await database.createOrUpdateTransaction(transactionNew);
      await setUpcomingNotifications(navigatorKey.currentContext!);
    },
  );
}

Future openUnpayPopup(
  BuildContext context,
  Transaction transaction, {
  Function? runBefore,
}) async {
  String transactionName = await getTransactionLabel(transaction);
  return await openPopup(context,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.unpublished_outlined
          : Icons.unpublished_rounded,
      title: "${"remove-payment".tr()}?",
      subtitle: transactionName,
      description: "remove-payment-description".tr(),
      onCancelLabel: "cancel".tr(),
      onCancel: () {
        popRoute(context, false);
      },
      onSubmitLabel: "remove".tr(),
      onSubmit: () async {
        if (runBefore != null) await runBefore();
        await database.deleteTransaction(transaction.transactionPk);
        Transaction transactionNew = transaction.copyWith(
          paid: false,
          sharedKey: const Value(null),
          transactionOriginalOwnerEmail: const Value(null),
          sharedDateUpdated: const Value(null),
          sharedStatus: const Value(null),
        );
        popRoute(context, true);
        await database.createOrUpdateTransaction(transactionNew);
        await setUpcomingNotifications(navigatorKey.currentContext!);
      });
}

Future openUnpayDebtCreditPopup(
  BuildContext context,
  Transaction transaction, {
  Function? runBefore,
}) async {
  String transactionName = await getTransactionLabel(transaction);
  return await openPopup(
    context,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.unpublished_outlined
        : Icons.unpublished_rounded,
    title: "${"remove-payment".tr()}?",
    subtitle: transactionName,
    description: "remove-payment-description".tr(),
    onCancelLabel: "cancel".tr(),
    onCancel: () {
      popRoute(context, false);
    },
    onSubmitLabel: "remove".tr(),
    onSubmit: () async {
      if (runBefore != null) await runBefore();
      Transaction transactionNew = transaction.copyWith(
        //we want it to count towards the total now - net is not zero
        paid: true,
      );
      popRoute(context, true);
      await database.createOrUpdateTransaction(transactionNew,
          updateSharedEntry: false);
    },
  );
}

Future<bool> markSubscriptionsAsPaid(BuildContext context,
    {int? iteration}) async {
  if (appStateSettings["automaticallyPaySubscriptions"] ||
      appStateSettings["automaticallyPayRepetitive"]) {
    // Loop through, because a new one that was created automatically may be past due
    if (iteration != null && iteration > 50) {
      return true;
    }
    List<Transaction> subscriptions = [
      if (appStateSettings["automaticallyPaySubscriptions"])
        ...(await database.getAllSubscriptions().$2),
      if (appStateSettings["automaticallyPayRepetitive"])
        ...(await database.getAllOverdueRepetitiveTransactions().$2)
    ];

    // Handle creation of paired transfer entries
    Map<String, String> relatedMatchingPairs =
        findMatchingPairsPks(subscriptions);

    bool hasUpdatedASubscription = false;
    for (Transaction transaction in subscriptions) {
      // Only mark it as paid if it was not marked as unpaid at any point (createdAnotherFutureTransaction == false)
      // Add one minute so that if a notification is tapped right away, it will automatically be marked as paid since it will be overdue
      if (transaction.createdAnotherFutureTransaction != true &&
          transaction.dateCreated
              .isBefore(DateTime.now().add(const Duration(minutes: 1)))) {
        hasUpdatedASubscription = true;
        Transaction transactionNew = transaction.copyWith(
          paid: true,
          dateCreated: transaction.dateCreated,
          createdAnotherFutureTransaction: const Value(true),
        );
        await database.createOrUpdateTransaction(transactionNew);
        if (transaction.categoryFk == "0" &&
            transaction.pairedTransactionFk != null &&
            relatedMatchingPairs[transaction.pairedTransactionFk] != null) {
          // print("PAIR:" +
          //     relatedMatchingPairs[transaction.transactionPk].toString());
          await createNewSubscriptionTransaction(context, transaction,
              closelyRelatedPairedTransactionFk:
                  relatedMatchingPairs[transaction.transactionPk]);
        } else {
          await createNewSubscriptionTransaction(context, transaction);
        }
      }
    }
    if (hasUpdatedASubscription) {
      await markSubscriptionsAsPaid(context, iteration: (iteration ?? 0) + 1);
    }
    print("Automatically paid subscriptions with iteration: $iteration");
  }
  return true;
}

Future<bool> markUpcomingAsPaid() async {
  if (appStateSettings["automaticallyPayUpcoming"]) {
    List<Transaction> upcoming =
        await database.getAllOverdueUpcomingTransactions().$2;
    for (Transaction transaction in upcoming) {
      // Only mark it as paid if it was not marked as unpaid at any point (createdAnotherFutureTransaction == false)
      // Add one minute so that if a notification is tapped right away, it will automatically be marked as paid since it will be overdue
      if (transaction.createdAnotherFutureTransaction != true &&
          transaction.dateCreated
              .isBefore(DateTime.now().add(const Duration(minutes: 1)))) {
        Transaction transactionNew = transaction.copyWith(
          paid: true,
          dateCreated: transaction.dateCreated,
        );
        await database.createOrUpdateTransaction(transactionNew);
      }
    }
    print("Automatically paid upcoming transactions");
  }
  return true;
}
