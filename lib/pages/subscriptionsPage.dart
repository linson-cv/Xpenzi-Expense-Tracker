import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pages/addBudgetPage.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/upcomingOverdueTransactionsPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/initializeNotifications.dart';
import 'package:budget/struct/upcomingTransactionsFunctions.dart';
import 'package:budget/widgets/animatedExpanded.dart';
import 'package:budget/widgets/dropdownSelect.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/navigationSidebar.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/selectedTransactionsAppBar.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/fab.dart';
import 'package:budget/widgets/fadeIn.dart';
import 'package:budget/widgets/noResults.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/transactionEntry/incomeAmountArrow.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/settings.dart';

class SubscriptionsPage extends StatefulWidget {
  const SubscriptionsPage({super.key});

  @override
  State<SubscriptionsPage> createState() => SubscriptionsPageState();
}

enum SelectedSubscriptionsType {
  monthly,
  yearly,
  total,
}

class SubscriptionsPageState extends State<SubscriptionsPage> {
  SelectedSubscriptionsType selectedType = SelectedSubscriptionsType
      .values[appStateSettings["selectedSubscriptionType"]];
  GlobalKey<PageFrameworkState> pageState = GlobalKey();

  void scrollToTop() {
    pageState.currentState?.scrollToTop();
  }

  @override
  Widget build(BuildContext context) {
    String pageId = "Subscriptions";

    return WillPopScope(
      onWillPop: () async {
        if ((globalSelectedID.value[pageId] ?? []).isNotEmpty) {
          globalSelectedID.value[pageId] = [];
          globalSelectedID.notifyListeners();
          return false;
        } else {
          return true;
        }
      },
      child: PageFramework(
        key: pageState,
        listID: pageId,
        floatingActionButton: AnimateFABDelayed(
          fab: AddFAB(
            tooltip: "add-subscription".tr(),
            openPage: const AddTransactionPage(
              selectedType: TransactionSpecialType.subscription,
              routesToPopAfterDelete: RoutesToPopAfterDelete.None,
            ),
          ),
        ),
        dragDownToDismiss: true,
        title: "subscriptions".tr(),
        actions: [
          CustomPopupMenuButton(
            showButtons: enableDoubleColumn(context),
            keepOutFirst: true,
            items: [
              DropdownItemMenu(
                id: "settings",
                label: "settings".tr(),
                icon: appStateSettings["outlinedIcons"]
                    ? Icons.more_vert_outlined
                    : Icons.more_vert_rounded,
                action: () {
                  openBottomSheet(
                    context,
                    const PopupFramework(
                      hasPadding: false,
                      child: SubscriptionSettings(),
                    ),
                  );
                },
              ),
            ],
          ),
        ],
        slivers: [
          SliverToBoxAdapter(
            child: TotalUpcomingHeaderPeriodSwitcher(
              transactionListStream: database.getAllSubscriptions().$1,
              selectedType: selectedType,
              setSelectedType: (chosenType) {
                setState(() {
                  selectedType = chosenType;
                });
              },
              selectedSubtitleTranslation: (selectedType) {
                return selectedType == SelectedSubscriptionsType.yearly
                    ? "yearly-subscriptions".tr()
                    : selectedType == SelectedSubscriptionsType.monthly
                        ? "monthly-subscriptions".tr()
                        : "total-subscriptions".tr();
              },
            ),
          ),
          StreamBuilder<List<Transaction>>(
            stream: database.getAllSubscriptions().$1,
            builder: (context, snapshot) {
              if (snapshot.hasData) {
                if (snapshot.data!.isEmpty) {
                  return SliverToBoxAdapter(
                      child: NoResults(
                          padding: const EdgeInsetsDirectional.only(
                            top: 15,
                            end: 30,
                            start: 30,
                          ),
                          message: "no-subscription-transactions".tr()));
                }
                return SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (BuildContext context, int index) {
                      Transaction transaction = snapshot.data![index];
                      return SwipeableScheduledEntry(
                        transaction: transaction,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const HorizontalBreak(
                                padding: EdgeInsetsDirectional.only(
                                    top: 4, bottom: 6)),
                            TransactionEntry(
                              aboveWidget: UpcomingTransactionDateHeader(
                                selectedType: selectedType,
                                transaction: transaction,
                              ),
                              openPage: AddTransactionPage(
                                transaction: transaction,
                                routesToPopAfterDelete:
                                    RoutesToPopAfterDelete.One,
                              ),
                              transaction: transaction,
                              listID: pageId,
                            ),
                            if (index == (snapshot.data?.length ?? 0) - 1)
                              const HorizontalBreak(
                                  padding: EdgeInsetsDirectional.only(
                                      top: 4, bottom: 6)),
                          ],
                        ),
                      );
                    },
                    childCount: snapshot.data?.length,
                  ),
                );
              } else {
                return const SliverToBoxAdapter();
              }
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 55)),
        ],
        selectedTransactionsAppBar: SelectedTransactionsAppBar(
          pageID: pageId,
        ),
      ),
    );
  }
}

class UpcomingTransactionDateHeader extends StatelessWidget {
  const UpcomingTransactionDateHeader({
    super.key,
    required this.transaction,
    required this.selectedType,
    this.useHorizontalPaddingConstrained = true,
  });

  final Transaction transaction;
  final SelectedSubscriptionsType? selectedType;
  final bool useHorizontalPaddingConstrained;

  @override
  Widget build(BuildContext context) {
    int daysDifference =
        DateTime.now().justDay().difference(transaction.dateCreated).inDays;
    final bool isRecurring =
        transaction.type == TransactionSpecialType.subscription ||
            transaction.type == TransactionSpecialType.repetitive;
    final bool canAct = transaction.paid == false &&
        transaction.skipPaid == false &&
        (isRecurring || transaction.type == TransactionSpecialType.upcoming);
    final String formattedDate = isRecurring
        ? getWordedDateShort(
            transaction.dateCreated,
            includeYear: transaction.dateCreated.year != DateTime.now().year,
            showTodayTomorrow: false,
          )
        : getWordedDateShortMore(transaction.dateCreated);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(bottom: 3, end: 5),
                child: Row(
                  children: [
                    Flexible(
                      child: TextFont(
                        text: isRecurring
                            ? (daysDifference > 0
                                ? "Due: $formattedDate"
                                : "Next: $formattedDate")
                            : formattedDate,
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                        maxLines: 1,
                      ),
                    ),
                    if (daysDifference != 0 &&
                        (!isRecurring || daysDifference > 0))
                      Flexible(
                        child: TextFont(
                          fontSize: 17,
                          maxLines: 1,
                          textColor: daysDifference > 0
                              ? getColor(context, "unPaidOverdue")
                              : getColor(context, "textLight"),
                          text: isRecurring
                              ? " • ${"overdue".tr().toLowerCase()}"
                              : " • ${daysDifference.abs()} ${daysDifference.abs() == 1
                                      ? "day".tr()
                                      : "days".tr()}${daysDifference > 0
                                      ? " ${"overdue".tr().toLowerCase()}"
                                      : ""}",
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (isRecurring)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    children: [
                      Icon(
                        appStateSettings["outlinedIcons"]
                            ? Icons.loop_outlined
                            : Icons.loop_rounded,
                        color: dynamicPastel(
                            context, Theme.of(context).colorScheme.primary,
                            amount: 0.4),
                        size: 14,
                      ),
                      const SizedBox(width: 3),
                      TextFont(
                        text: "${transaction.periodLength} ${transaction.periodLength == 1
                                ? nameRecurrence[transaction.reoccurrence]
                                    .toString()
                                    .toLowerCase()
                                    .tr()
                                    .toLowerCase()
                                : namesRecurrence[transaction.reoccurrence]
                                    .toString()
                                    .toLowerCase()
                                    .tr()
                                    .toLowerCase()}",
                        fontSize: 14,
                        textColor: dynamicPastel(
                            context, Theme.of(context).colorScheme.primary,
                            amount: 0.4),
                      ),
                    ],
                  ),
                  if (selectedType != null)
                    AnimatedSizeSwitcher(
                      child: selectedType == SelectedSubscriptionsType.total
                          ? Container(
                              key: ValueKey(selectedType.toString()),
                            )
                          : TextFont(
                              key: ValueKey(selectedType.toString()),
                              text: "${convertToMoney(
                                    Provider.of<AllWallets>(context),
                                    getTotalSubscriptions(
                                        Provider.of<AllWallets>(context),
                                        selectedType ??
                                            SelectedSubscriptionsType.monthly,
                                        [transaction]),
                                  )} / ${(selectedType ==
                                              SelectedSubscriptionsType.monthly
                                          ? "month".tr()
                                          : selectedType ==
                                                  SelectedSubscriptionsType
                                                      .yearly
                                              ? "year".tr()
                                              : "")
                                      .toLowerCase()}",
                              fontSize: 14,
                              textColor: dynamicPastel(context,
                                  Theme.of(context).colorScheme.primary,
                                  amount: 0.4),
                            ),
                    ),
                ],
              ),
          ],
        ),
        if (canAct)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 4, bottom: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _HeaderActionPill(
                  label: "skip".tr().capitalizeFirst,
                  icon: appStateSettings["outlinedIcons"]
                      ? Icons.skip_next_outlined
                      : Icons.skip_next_rounded,
                  isPrimary: false,
                  onTap: () => openSkipPopup(context, transaction),
                ),
                const SizedBox(width: 8),
                _HeaderActionPill(
                  label: (transaction.income ? "deposit".tr() : "pay".tr())
                      .capitalizeFirst,
                  icon: appStateSettings["outlinedIcons"]
                      ? Icons.check_circle_outlined
                      : Icons.check_circle_rounded,
                  isPrimary: true,
                  onTap: () => openPayPopup(context, transaction),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _HeaderActionPill extends StatelessWidget {
  const _HeaderActionPill({
    required this.label,
    required this.icon,
    required this.isPrimary,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool isPrimary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Color bgColor = isPrimary
        ? colorScheme.primaryContainer
        : (appStateSettings["materialYou"]
            ? colorScheme.secondaryContainer.withValues(alpha: 0.65)
            : getColor(context, "lightDarkAccent"));
    final Color fgColor = isPrimary
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSecondaryContainer;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 10,
              vertical: 4.5,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: fgColor),
                const SizedBox(width: 4),
                TextFont(
                  text: label,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  textColor: fgColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SwipeableScheduledEntry extends StatelessWidget {
  const SwipeableScheduledEntry({
    super.key,
    required this.transaction,
    required this.child,
  });

  final Transaction transaction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bool canSwipe = transaction.paid == false &&
        transaction.skipPaid == false &&
        (transaction.type == TransactionSpecialType.subscription ||
            transaction.type == TransactionSpecialType.repetitive ||
            transaction.type == TransactionSpecialType.upcoming);
    if (!canSwipe) return child;

    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final String payLabel =
        (transaction.income ? "deposit".tr() : "pay".tr()).capitalizeFirst;
    final String skipLabel = "skip".tr().capitalizeFirst;

    return Dismissible(
      key: ValueKey("swipe_${transaction.transactionPk}"),
      direction: DismissDirection.horizontal,
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          await markAsPaid(transaction: transaction);
        } else if (direction == DismissDirection.endToStart) {
          await markAsSkipped(transaction: transaction);
        }
        return false;
      },
      background: Container(
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
        color: colorScheme.primaryContainer.withValues(alpha: 0.75),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              appStateSettings["outlinedIcons"]
                  ? Icons.check_circle_outlined
                  : Icons.check_circle_rounded,
              color: colorScheme.onPrimaryContainer,
            ),
            const SizedBox(width: 8),
            TextFont(
              text: payLabel,
              fontSize: 14,
              fontWeight: FontWeight.bold,
              textColor: colorScheme.onPrimaryContainer,
            ),
          ],
        ),
      ),
      secondaryBackground: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
        color: colorScheme.secondaryContainer.withValues(alpha: 0.75),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFont(
              text: skipLabel,
              fontSize: 14,
              fontWeight: FontWeight.bold,
              textColor: colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 8),
            Icon(
              appStateSettings["outlinedIcons"]
                  ? Icons.skip_next_outlined
                  : Icons.skip_next_rounded,
              color: colorScheme.onSecondaryContainer,
            ),
          ],
        ),
      ),
      child: child,
    );
  }
}

class SubscriptionSettings extends StatelessWidget {
  const SubscriptionSettings({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        AutoPaySubscriptionsSetting(),
        AutoPaySettingDescription(),
      ],
    );
  }
}

class AutoPaySubscriptionsSetting extends StatelessWidget {
  const AutoPaySubscriptionsSetting({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsContainerSwitch(
      title: "pay-subscriptions".tr(),
      description: "pay-subscriptions-description".tr(),
      onSwitched: (value) async {
        // Need to change setting first, otherwise the function would not run!
        await updateSettings("automaticallyPaySubscriptions", value,
            updateGlobalState: false);
        await markSubscriptionsAsPaid(context);
        await setUpcomingNotifications(context);
      },
      initialValue: appStateSettings["automaticallyPaySubscriptions"],
      icon: getTransactionTypeIcon(TransactionSpecialType.subscription),
    );
  }
}

class TotalUpcomingHeaderPeriodSwitcher extends StatelessWidget {
  const TotalUpcomingHeaderPeriodSwitcher({
    required this.selectedType,
    required this.setSelectedType,
    required this.transactionListStream,
    required this.selectedSubtitleTranslation,
    super.key,
  });
  final SelectedSubscriptionsType selectedType;
  final Function(SelectedSubscriptionsType) setSelectedType;
  final Stream<List<Transaction>>? transactionListStream;
  final String Function(SelectedSubscriptionsType) selectedSubtitleTranslation;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(
          top: 30, start: 20, end: 20, bottom: 35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          StreamBuilder<List<Transaction>>(
            stream: transactionListStream,
            builder: (context, snapshot) {
              double total = getTotalSubscriptions(
                  Provider.of<AllWallets>(context),
                  selectedType,
                  snapshot.data);
              return AmountWithColorAndArrow(
                showIncomeArrow: true,
                totalSpent: total,
                fontSize: 30,
                iconSize: 30,
                iconWidth: 20,
                textColor: getColor(context, "black"),
              );
            },
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 5),
            child: AnimatedSizeSwitcher(
              clipBehavior: Clip.none,
              child: TextFont(
                key: ValueKey(selectedType.toString()),
                text: selectedSubtitleTranslation(selectedType),
                fontSize: 16,
                maxLines: 2,
                textAlign: TextAlign.center,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 18.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Button(
                    key: ValueKey(
                        selectedType != SelectedSubscriptionsType.monthly),
                    color: selectedType != SelectedSubscriptionsType.monthly
                        ? dynamicPastel(context,
                            Theme.of(context).colorScheme.secondaryContainer,
                            amount: appStateSettings["materialYou"] ? 0.2 : 0.7)
                        : null,
                    textColor: selectedType != SelectedSubscriptionsType.monthly
                        ? getColor(context, "black").withValues(alpha: 0.5)
                        : getColor(context, "black"),
                    label: "monthly".tr(),
                    onTap: () {
                      setSelectedType(SelectedSubscriptionsType.monthly);
                      updateSettings("selectedSubscriptionType",
                          SelectedSubscriptionsType.monthly.index,
                          pagesNeedingRefresh: [], updateGlobalState: false);
                    },
                    fontSize: 12,
                    padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 16, vertical: 13),
                  ),
                ),
                const SizedBox(width: 7),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Button(
                    key: ValueKey(
                        selectedType != SelectedSubscriptionsType.yearly),
                    color: selectedType != SelectedSubscriptionsType.yearly
                        ? dynamicPastel(context,
                            Theme.of(context).colorScheme.secondaryContainer,
                            amount: appStateSettings["materialYou"] ? 0.2 : 0.7)
                        : null,
                    textColor: selectedType != SelectedSubscriptionsType.yearly
                        ? getColor(context, "black").withValues(alpha: 0.5)
                        : getColor(context, "black"),
                    label: "yearly".tr(),
                    onTap: () {
                      setSelectedType(SelectedSubscriptionsType.yearly);
                      updateSettings("selectedSubscriptionType",
                          SelectedSubscriptionsType.yearly.index,
                          pagesNeedingRefresh: [], updateGlobalState: false);
                    },
                    fontSize: 12,
                    padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 16, vertical: 13),
                  ),
                ),
                const SizedBox(width: 7),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Button(
                    key: ValueKey(
                        selectedType != SelectedSubscriptionsType.total),
                    color: selectedType != SelectedSubscriptionsType.total
                        ? dynamicPastel(context,
                            Theme.of(context).colorScheme.secondaryContainer,
                            amount: appStateSettings["materialYou"] ? 0.2 : 0.7)
                        : null,
                    textColor: selectedType != SelectedSubscriptionsType.total
                        ? getColor(context, "black").withValues(alpha: 0.5)
                        : getColor(context, "black"),
                    label: "total".tr(),
                    onTap: () {
                      setSelectedType(SelectedSubscriptionsType.total);
                      updateSettings("selectedSubscriptionType",
                          SelectedSubscriptionsType.total.index,
                          pagesNeedingRefresh: [], updateGlobalState: false);
                    },
                    fontSize: 12,
                    padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 16, vertical: 13),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
