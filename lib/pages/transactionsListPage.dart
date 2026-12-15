import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/pages/upcomingOverdueTransactionsPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/askAiBottomSheet.dart';
import 'package:budget/widgets/dropdownSelect.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/navigationSidebar.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/scrollbarWrap.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/transactionsSearchPage.dart';
import 'package:budget/widgets/selectedTransactionsAppBar.dart';
import 'package:budget/widgets/monthSelector.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/transactionEntries.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:budget/widgets/util/sliverPinnedOverlapInjector.dart';
import 'package:budget/widgets/util/multiDirectionalInfiniteScroll.dart';
import 'package:budget/widgets/sliverStickyHeaderIfTall.dart';
import 'package:budget/widgets/changePagesArrows.dart';

import 'package:budget/widgets/selectChips.dart';
import 'package:budget/colors.dart';

class TransactionsListPage extends StatefulWidget {
  const TransactionsListPage({super.key});

  @override
  State<TransactionsListPage> createState() => TransactionsListPageState();
}

class TransactionsListPageState extends State<TransactionsListPage>
    with TickerProviderStateMixin {
  final pageId = "Transactions";
  final ScrollController _scrollController = ScrollController();
  final PageController _pageController = PageController(initialPage: 1000000);
  final ValueNotifier<bool> _isScrolled = ValueNotifier<bool>(false);
  int _currentPageOffset = 0;
  String? _uncategorizedCategoryPk;
  List<int> selectedTransactionIDs = [];
  GlobalKey<MonthSelectorState> monthSelectorStateKey = GlobalKey();
  SearchFilters searchFilters = SearchFilters();

  void refreshState() {
    setState(() {});
  }

  void scrollToTop({int duration = 1200}) {
    if (_scrollController.offset <= 0) {
      pushRoute(context, const TransactionsSearchPage());
    } else {
      _scrollController.animateTo(0,
          duration: Duration(
              milliseconds: (getPlatform() == PlatformOS.isIOS
                      ? duration * 0.2
                      : duration)
                  .round()),
          curve: getPlatform() == PlatformOS.isIOS
              ? Curves.easeInOut
              : Curves.elasticOut);
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final bool scrolled = _scrollController.offset > 36;
    if (scrolled != _isScrolled.value) {
      _isScrolled.value = scrolled;
    }
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    searchFilters.loadFilterString(
      appStateSettings["transactionsListPageSetFiltersString"],
      skipDateTimeRange: true,
      skipSearchQuery: true,
    );
    _loadUncategorizedCategoryPk();
  }

  Future<void> _loadUncategorizedCategoryPk() async {
    final List<TransactionCategory> cats =
        await database.getAllCategories(allCategories: true);
    String? matchPk;
    for (final TransactionCategory c in cats) {
      if (c.categoryPk == "0") continue;
      final String lower = c.name.trim().toLowerCase();
      if (lower.contains("uncategorized") ||
          lower == "other" ||
          lower == "others" ||
          lower == "misc" ||
          lower == "general") {
        matchPk = c.categoryPk;
        break;
      }
    }
    if (mounted && matchPk != null) {
      setState(() {
        _uncategorizedCategoryPk = matchPk;
      });
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _isScrolled.dispose();
    _scrollController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> selectFilters(BuildContext context) async {
    await openBottomSheet(
      context,
      PopupFramework(
        title: "filters".tr(),
        hasPadding: false,
        child: TransactionFiltersSelection(
          setSearchFilters: setSearchFilters,
          searchFilters: searchFilters,
          clearSearchFilters: clearSearchFilters,
        ),
      ),
    );
    Future.delayed(const Duration(milliseconds: 250), () {
      updateSettings(
        "transactionsListPageSetFiltersString",
        searchFilters.getFilterString(),
        updateGlobalState: false,
      );
      setState(() {});
    });
  }

  Future<void> selectSort(BuildContext context) async {
    await openBottomSheet(
      context,
      PopupFramework(
        title: "sort".tr(),
        hasPadding: false,
        child: TransactionSortSelection(
          setSearchFilters: setSearchFilters,
          searchFilters: searchFilters,
        ),
      ),
    );
    Future.delayed(const Duration(milliseconds: 250), () {
      updateSettings(
        "transactionsListPageSetFiltersString",
        searchFilters.getFilterString(),
        updateGlobalState: false,
      );
      setState(() {});
    });
  }

  void setSearchFilters(SearchFilters searchFilters) {
    this.searchFilters = searchFilters;
  }

  void clearSearchFilters() {
    searchFilters.clearSearchFilters();
    updateSettings("transactionsListPageSetFiltersString", null,
        updateGlobalState: false);
    setState(() {});
  }

  void changePage(int difference) {
    _pageController.animateToPage(
      (_pageController.page ?? _pageController.initialPage).round() +
          difference,
      duration: const Duration(milliseconds: 1000),
      curve: Curves.easeInOutCubicEmphasized,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: "transactions".tr(),
      listID: pageId,
      scrollController: _scrollController,
      selectedTransactionsAppBar: SelectedTransactionsAppBar(pageID: pageId),
      scrollbar: false,
      actions: [
        ValueListenableBuilder<bool>(
          valueListenable: _isScrolled,
          builder: (context, isScrolled, _) {
            return CustomPopupMenuButton(
              showButtons: !isScrolled,
              keepOutFirst: false,
              buttonPadding: 6,
              items: [
                DropdownItemMenu(
                  id: "ask-ai",
                  label: "Ask AI",
                  icon: Icons.auto_awesome_rounded,
                  action: () {
                    openAskAiBottomSheet(context);
                  },
                ),
                DropdownItemMenu(
                  id: "search",
                  label: "search-transactions".tr(),
                  icon: appStateSettings["outlinedIcons"]
                      ? Icons.search_outlined
                      : Icons.search_rounded,
                  action: () {
                    pushRoute(context, const TransactionsSearchPage());
                  },
                ),
                DropdownItemMenu(
                  id: "filters",
                  label: "filters".tr(),
                  icon: appStateSettings["outlinedIcons"]
                      ? Icons.filter_alt_outlined
                      : Icons.filter_alt_rounded,
                  selected: searchFilters.isClear() == false,
                  action: () {
                    selectFilters(context);
                  },
                ),
                DropdownItemMenu(
                  id: "sort",
                  label: "sort".tr(),
                  icon: appStateSettings["outlinedIcons"]
                      ? Icons.sort_outlined
                      : Icons.sort_rounded,
                  selected: searchFilters.sortOption !=
                          TransactionSortOption.dateCreated ||
                      searchFilters.sortAscending != false,
                  action: () {
                    selectSort(context);
                  },
                ),
                DropdownItemMenu(
                  id: "preferences",
                  label: "preferences".tr(),
                  icon: appStateSettings["outlinedIcons"]
                      ? Icons.settings_outlined
                      : Icons.settings_rounded,
                  action: () {
                    openBottomSheet(
                      context,
                      PopupFramework(
                        title: "preferences".tr(),
                        child: StatefulBuilder(
                          builder: (context, setPopupState) {
                            return SettingsContainerSwitch(
                              title: "Pin Account Filters",
                              description:
                                  "Keep account quick-filter chips visible at the top of the transaction list",
                              icon: appStateSettings["outlinedIcons"]
                                  ? Icons.push_pin_outlined
                                  : Icons.push_pin_rounded,
                              initialValue:
                                  appStateSettings["pinAccountFilters"] == true,
                              onSwitched: (value) {
                                updateSettings("pinAccountFilters", value,
                                    updateGlobalState: true);
                                setPopupState(() {});
                                setState(() {});
                              },
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ],
      customScrollViewBuilder: (_, scrollPhysics, sliverAppBar) {
        return ValueListenableBuilder(
          valueListenable: cancelParentScroll,
          builder: (context, value, widget) {
            return NestedScrollView(
              controller: _scrollController,
              physics:
                  value ? const NeverScrollableScrollPhysics() : scrollPhysics,
              headerSliverBuilder:
                  (BuildContext contextHeader, bool innerBoxIsScrolled) {
                return <Widget>[
                  SliverOverlapAbsorber(
                    handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                        contextHeader),
                    sliver: MultiSliver(
                      children: [
                        sliverAppBar,
                        SliverStickyHeaderIfTall(
                          child: MonthSelector(
                            key: monthSelectorStateKey,
                            setSelectedDateStart:
                                (DateTime currentDateTime, int index) {
                              if (((_pageController.page ?? 0) -
                                          index -
                                          _pageController.initialPage)
                                      .abs() ==
                                  1) {
                                _pageController.animateToPage(
                                  _pageController.initialPage + index,
                                  duration: const Duration(milliseconds: 1000),
                                  curve: Curves.easeInOutCubicEmphasized,
                                );
                              } else {
                                _pageController.jumpToPage(
                                  _pageController.initialPage + index,
                                );
                              }
                            },
                          ),
                        ),
                        if (appStateSettings["pinAccountFilters"] == true ||
                            appStateSettings["showWalletSwitcher"] == true)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: PinnedAccountFilterChips(
                                searchFilters: searchFilters,
                                onWalletSelected: (walletPk) {
                                  setState(() {
                                    if (searchFilters.walletPks
                                        .contains(walletPk)) {
                                      searchFilters.walletPks.remove(walletPk);
                                    } else {
                                      searchFilters.walletPks.add(walletPk);
                                    }
                                  });
                                  updateSettings(
                                    "transactionsListPageSetFiltersString",
                                    searchFilters.getFilterString(),
                                    updateGlobalState: false,
                                  );
                                },
                              ),
                            ),
                          ),
                        const SliverToBoxAdapter(child: SizedBox(height: 5)),
                        SliverToBoxAdapter(
                          child: _QuickHistoryFilterChips(
                            isCurrentMonth: _currentPageOffset == 0,
                            searchFilters: searchFilters,
                            uncategorizedCategoryPk: _uncategorizedCategoryPk,
                            onJumpToCurrentMonth: () {
                              if (_currentPageOffset == 0) return;
                              _pageController.animateToPage(
                                _pageController.initialPage,
                                duration: const Duration(milliseconds: 500),
                                curve: Curves.easeInOutCubicEmphasized,
                              );
                            },
                            onToggleExpenseIncome: (ExpenseIncome type) {
                              setState(() {
                                if (searchFilters.expenseIncome
                                    .contains(type)) {
                                  searchFilters.expenseIncome.remove(type);
                                } else {
                                  searchFilters.expenseIncome
                                    ..clear()
                                    ..add(type);
                                }
                              });
                              updateSettings(
                                "transactionsListPageSetFiltersString",
                                searchFilters.getFilterString(),
                                updateGlobalState: false,
                              );
                            },
                            onToggleUncategorized: () {
                              final String? pk = _uncategorizedCategoryPk;
                              if (pk == null) return;
                              setState(() {
                                if (searchFilters.categoryPks.contains(pk)) {
                                  searchFilters.categoryPks.remove(pk);
                                } else {
                                  searchFilters.categoryPks.add(pk);
                                }
                              });
                              updateSettings(
                                "transactionsListPageSetFiltersString",
                                searchFilters.getFilterString(),
                                updateGlobalState: false,
                              );
                            },
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: AppliedFilterChips(
                            searchFilters: searchFilters,
                            openFiltersSelection: () {
                              selectFilters(context);
                            },
                            clearSearchFilters: clearSearchFilters,
                            padding: const EdgeInsetsDirectional.symmetric(
                                vertical: 5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ];
              },
              body: ChangePagesArrows(
                onArrowLeft: () => changePage(-1),
                onArrowRight: () => changePage(1),
                child: Builder(
                  builder: (contextPageView) {
                    return PageView.builder(
                      controller: _pageController,
                      onPageChanged: (int index) {
                        final int pageOffset =
                            index - _pageController.initialPage;
                        if (_currentPageOffset != pageOffset) {
                          setState(() {
                            _currentPageOffset = pageOffset;
                          });
                        }
                        DateTime startDate = DateTime.now()
                            .firstDayOfMonth()
                            .justDay(monthOffset: pageOffset);
                        monthSelectorStateKey.currentState
                            ?.setSelectedDateStart(startDate, pageOffset);
                        double middle = -(MediaQuery.sizeOf(context).width -
                                    getWidthNavigationSidebar(context)) /
                                2 +
                            100 / 2;
                        monthSelectorStateKey.currentState
                            ?.scrollTo(middle + (pageOffset - 1) * 100 + 100);
                      },
                      itemBuilder: (BuildContext context, int index) {
                        final int pageOffset =
                            index - _pageController.initialPage;
                        DateTime startDate = DateTime.now()
                            .firstDayOfMonth()
                            .justDay(monthOffset: pageOffset);

                        return ScrollbarWrap(
                          child: CustomScrollView(
                            slivers: [
                              SliverPinnedOverlapInjector(
                                handle: NestedScrollView
                                    .sliverOverlapAbsorberHandleFor(
                                        contextPageView),
                              ),
                              TransactionEntries(
                                searchFilters: searchFilters,
                                renderType: appStateSettings["appAnimations"] !=
                                        AppAnimations.all.index
                                    ? TransactionEntriesRenderType
                                        .sliversNotSticky
                                    : TransactionEntriesRenderType
                                        .implicitlyAnimatedSlivers,
                                startDate,
                                DateTime(startDate.year, startDate.month + 1,
                                    startDate.day - 1),
                                listID: pageId,
                                noResultsMessage:
                                    "${"no-transactions-for".tr()} ${getMonth(startDate, includeYear: startDate.year != DateTime.now().year)}.",
                                showTotalCashFlow: true,
                                enableSpendingSummary: true,
                                showSpendingSummary: appStateSettings[
                                    "showTransactionsMonthlySpendingSummary"],
                                onLongPressSpendingSummary: () {
                                  openBottomSheet(
                                    context,
                                    PopupFramework(
                                      hasPadding: false,
                                      child: Column(
                                        children: [
                                          Padding(
                                            padding: const EdgeInsetsDirectional
                                                .symmetric(horizontal: 8),
                                            child: TextFont(
                                              text:
                                                  "enabled-in-settings-at-any-time"
                                                      .tr(),
                                              fontSize: 14,
                                              maxLines: 5,
                                              textAlign: TextAlign.center,
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                          const ShowTransactionsMonthlySpendingSummarySettingToggle(),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                              const SliverToBoxAdapter(
                                child: SizedBox(
                                  height: 40,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _QuickHistoryFilterChips extends StatelessWidget {
  const _QuickHistoryFilterChips({
    required this.isCurrentMonth,
    required this.searchFilters,
    required this.uncategorizedCategoryPk,
    required this.onJumpToCurrentMonth,
    required this.onToggleExpenseIncome,
    required this.onToggleUncategorized,
  });

  final bool isCurrentMonth;
  final SearchFilters searchFilters;
  final String? uncategorizedCategoryPk;
  final VoidCallback onJumpToCurrentMonth;
  final ValueChanged<ExpenseIncome> onToggleExpenseIncome;
  final VoidCallback onToggleUncategorized;

  @override
  Widget build(BuildContext context) {
    final bool isExpense =
        searchFilters.expenseIncome.contains(ExpenseIncome.expense);
    final bool isIncome =
        searchFilters.expenseIncome.contains(ExpenseIncome.income);
    final bool isUncategorized = uncategorizedCategoryPk != null &&
        searchFilters.categoryPks.contains(uncategorizedCategoryPk);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsetsDirectional.symmetric(
        horizontal: getHorizontalPaddingConstrained(context) + 14,
        vertical: 4,
      ),
      child: Row(
        children: [
          _QuickFilterPill(
            label: "This Month",
            selected: isCurrentMonth,
            onTap: onJumpToCurrentMonth,
          ),
          const SizedBox(width: 8),
          _QuickFilterPill(
            label: "expense".tr().capitalizeFirst,
            selected: isExpense,
            accentColor: getColor(context, "expenseAmount"),
            onTap: () => onToggleExpenseIncome(ExpenseIncome.expense),
          ),
          const SizedBox(width: 8),
          _QuickFilterPill(
            label: "income".tr().capitalizeFirst,
            selected: isIncome,
            accentColor: getColor(context, "incomeAmount"),
            onTap: () => onToggleExpenseIncome(ExpenseIncome.income),
          ),
          if (uncategorizedCategoryPk != null) ...[
            const SizedBox(width: 8),
            _QuickFilterPill(
              label: "Uncategorized",
              selected: isUncategorized,
              onTap: onToggleUncategorized,
            ),
          ],
        ],
      ),
    );
  }
}

class _QuickFilterPill extends StatelessWidget {
  const _QuickFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.accentColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Color bgColor = selected
        ? (accentColor != null
            ? accentColor!.withValues(alpha: 0.16)
            : colorScheme.primaryContainer)
        : (appStateSettings["materialYou"]
            ? colorScheme.secondaryContainer.withValues(alpha: 0.45)
            : colorScheme.surfaceContainerHighest.withValues(alpha: 0.55));
    final Color borderColor = selected
        ? (accentColor ?? colorScheme.primary).withValues(alpha: 0.55)
        : colorScheme.outlineVariant.withValues(alpha: 0.4);
    final Color fgColor = selected
        ? (accentColor ?? colorScheme.onPrimaryContainer)
        : colorScheme.onSurface.withValues(alpha: 0.85);

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 12,
              vertical: 6,
            ),
            child: TextFont(
              text: label,
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              textColor: fgColor,
            ),
          ),
        ),
      ),
    );
  }
}

class TransactionsSettings extends StatelessWidget {
  const TransactionsSettings({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        AutoPayTransactionsSetting(),
        MarkAsPaidOnDaySetting(),
        NetSpendingDayTotalSetting(),
        ShowTransactionsMonthlySpendingSummarySettingToggle(),
        ShowTransactionsBalanceTransferTabSettingToggle(),
        PinAccountFilterSettingToggle(),
      ],
    );
  }
}

class PinAccountFilterSettingToggle extends StatelessWidget {
  const PinAccountFilterSettingToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsContainerSwitch(
      title: "Pin Account Filter",
      description: "Keep account filter persistent across transaction views",
      onSwitched: (value) {
        updateSettings("showWalletSwitcher", value,
            updateGlobalState: true, pagesNeedingRefresh: [1]);
      },
      initialValue: appStateSettings["showWalletSwitcher"] ?? false,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.push_pin_outlined
          : Icons.push_pin_rounded,
    );
  }
}

class AutoPayTransactionsSetting extends StatelessWidget {
  const AutoPayTransactionsSetting({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsContainer(
      title: "auto-mark-transactions".tr(),
      description: "auto-mark-transactions-description".tr(),
      icon: appStateSettings["outlinedIcons"]
          ? Icons.check_circle_outlined
          : Icons.check_circle_rounded,
      onTap: () {
        openBottomSheet(
          context,
          const PopupFramework(
            hasPadding: false,
            child: UpcomingOverdueSettings(),
          ),
        );
      },
    );
  }
}

class ShowTransactionsMonthlySpendingSummarySettingToggle
    extends StatelessWidget {
  const ShowTransactionsMonthlySpendingSummarySettingToggle({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsContainerSwitch(
      title: "monthly-spending-summary".tr(),
      description: "monthly-spending-summary-description".tr(),
      onSwitched: (value) {
        updateSettings("showTransactionsMonthlySpendingSummary", value,
            updateGlobalState: false, pagesNeedingRefresh: [1]);
      },
      initialValue: appStateSettings["showTransactionsMonthlySpendingSummary"],
      icon: appStateSettings["outlinedIcons"]
          ? Icons.balance_outlined
          : Icons.balance_rounded,
    );
  }
}

class ShowTransactionsBalanceTransferTabSettingToggle extends StatelessWidget {
  const ShowTransactionsBalanceTransferTabSettingToggle({super.key});

  @override
  Widget build(BuildContext context) {
    if (Provider.of<AllWallets>(context).indexedByPk.keys.length <= 1) {
      return const SizedBox.shrink();
    }
    return SettingsContainerSwitch(
      title: "show-balance-transfer-tab".tr(),
      description: "show-balance-transfer-tab-description".tr(),
      onSwitched: (value) {
        updateSettings("showTransactionsBalanceTransferTab", value,
            updateGlobalState: false);
      },
      initialValue: appStateSettings["showTransactionsBalanceTransferTab"],
      icon: appStateSettings["outlinedIcons"]
          ? Icons.compare_arrows_outlined
          : Icons.compare_arrows_rounded,
    );
  }
}

class NetSpendingDayTotalSetting extends StatelessWidget {
  const NetSpendingDayTotalSetting({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsContainerDropdown(
      title: "date-banner-total".tr(),
      icon: appStateSettings["outlinedIcons"]
          ? Icons.playlist_add_outlined
          : Icons.playlist_add_rounded,
      initial: appStateSettings["netSpendingDayTotal"].toString(),
      items: const ["false", "true"],
      onChanged: (value) async {
        updateSettings("netSpendingDayTotal", value == "true" ? true : false,
            updateGlobalState: true, pagesNeedingRefresh: [1]);
      },
      getLabel: (item) {
        if (item == "false") return "day-total".tr().capitalizeFirst;
        if (item == "true") return "net-total".tr().capitalizeFirst;
      },
    );
  }
}

class PinnedAccountFilterChips extends StatelessWidget {
  const PinnedAccountFilterChips({
    required this.searchFilters,
    required this.onWalletSelected,
    super.key,
  });

  final SearchFilters searchFilters;
  final Function(String walletPk) onWalletSelected;

  @override
  Widget build(BuildContext context) {
    final wallets = Provider.of<AllWallets>(context).list;
    if (wallets.isEmpty) return const SizedBox.shrink();

    return SelectChips(
      items: wallets,
      getLabel: (TransactionWallet item) {
        return getWalletStringName(Provider.of<AllWallets>(context), item);
      },
      onSelected: (TransactionWallet item) {
        onWalletSelected(item.walletPk);
      },
      getSelected: (TransactionWallet item) {
        return searchFilters.walletPks.contains(item.walletPk);
      },
      getCustomBorderColor: (TransactionWallet item) {
        return dynamicPastel(
          context,
          lightenPastel(
            HexColor(
              item.colour,
              defaultColor: Theme.of(context).colorScheme.primary,
            ),
            amount: 0.3,
          ),
          amount: 0.4,
        );
      },
    );
  }
}
