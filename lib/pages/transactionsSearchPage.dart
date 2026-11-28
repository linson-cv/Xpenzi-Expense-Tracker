import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/fab.dart';
import 'package:budget/widgets/fadeIn.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/selectedTransactionsAppBar.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:budget/widgets/transactionEntries.dart';
import 'package:budget/widgets/transactionEntry/transactionEntry.dart';
import 'package:budget/widgets/util/debouncer.dart';
import 'package:budget/widgets/util/showDatePicker.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:budget/colors.dart';
import 'package:budget/widgets/askAiBottomSheet.dart';
import 'package:budget/widgets/framework/popupFramework.dart';

int roundToNearestNextFifthYear(int year) {
  return (((year + 5) / 5).ceil()) * 5;
}

class TransactionsSearchPage extends StatefulWidget {
  const TransactionsSearchPage({
    this.initialFilters,
    this.initialSearchQuery,
    super.key,
  });

  final SearchFilters? initialFilters;
  final String? initialSearchQuery;

  @override
  State<TransactionsSearchPage> createState() => TransactionsSearchPageState();
}

class TransactionsSearchPageState extends State<TransactionsSearchPage>
    with TickerProviderStateMixin {
  void refreshState() {
    setState(() {});
  }

  late AnimationController _animationControllerSearch;
  final _debouncer = Debouncer(milliseconds: 500);
  late SearchFilters searchFilters;
  TextEditingController searchInputController = TextEditingController();

  @override
  void initState() {
    searchFilters = widget.initialFilters != null
        ? widget.initialFilters!
        : SearchFilters();
    if (widget.initialFilters == null) {
      searchFilters.loadFilterString(
        appStateSettings["searchTransactionsSetFiltersString"],
        skipDateTimeRange: false,
        skipSearchQuery: true,
      );
    }

    if (widget.initialSearchQuery != null &&
        widget.initialSearchQuery!.trim().isNotEmpty) {
      searchFilters.searchQuery = widget.initialSearchQuery!.trim();
      searchInputController.text = widget.initialSearchQuery!.trim();
    }

    _animationControllerSearch = AnimationController(vsync: this, value: 1);
    super.initState();
  }

  @override
  void dispose() {
    _debouncer.dispose();
    _animationControllerSearch.dispose();
    searchInputController.dispose();
    super.dispose();
  }

  _scrollListener(position) {
    double percent = position / (MediaQuery.paddingOf(context).top + 65 + 50);
    if (percent >= 0 && percent <= 1) {
      _animationControllerSearch.value = 1 - percent;
    }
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
        "searchTransactionsSetFiltersString",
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
      if (!mounted) return;
      updateSettings(
        "searchTransactionsSetFiltersString",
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
    // Don't change the DateTime selected, as its handles separately
    DateTimeRange? dateTimeRange = searchFilters.dateTimeRange;
    // Only clear the search query if there are special filters
    // identified within the search query
    String? savedSearchQuery;
    ParsedDateTimeQuery? parsedDateTimeQuery = searchFilters.searchQuery == null
        ? null
        : parseSearchQueryForDateTimeText(searchFilters.searchQuery ?? "");
    (double, double)? bounds = searchFilters.searchQuery == null
        ? null
        : parseSearchQueryForAmountText(searchFilters.searchQuery ?? "");
    if (parsedDateTimeQuery != null || bounds != null) {
      savedSearchQuery = null;
      setTextInput(searchInputController, "");
    } else {
      savedSearchQuery = searchFilters.searchQuery;
    }
    searchFilters.clearSearchFilters();
    searchFilters.dateTimeRange = dateTimeRange;
    searchFilters.searchQuery = savedSearchQuery;
    updateSettings("searchTransactionsSetFiltersString", null,
        updateGlobalState: false);
    setState(() {});
  }

  Future<void> selectDateRange(BuildContext context) async {
    final DateTimeRangeOrAllTime picked = await showCustomDateRangePicker(
      context,
      DateTimeRangeOrAllTime(
        allTime: searchFilters.dateTimeRange == null,
        dateTimeRange: searchFilters.dateTimeRange,
      ),
      initialEntryMode: DatePickerEntryMode.input,
      allTimeButton: true,
    );
    if (searchFilters.dateTimeRange != picked.dateTimeRange) {
      Future.delayed(const Duration(milliseconds: 175), () {
        setState(() {
          searchFilters.dateTimeRange = picked.dateTimeRange;
        });
        updateSettings(
          "searchTransactionsSetFiltersString",
          searchFilters.getFilterString(),
          updateGlobalState: false,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: globalSelectedID,
      child: PageFramework(
        scrollToTopButton: true,
        scrollToBottomButton: true,
        listID: "TransactionsSearch",
        dragDownToDismiss: true,
        onScroll: _scrollListener,
        title: "search".tr(),
        floatingActionButton: AnimateFABDelayed(
          fab: AddFAB(
            tooltip: "add-transaction".tr(),
            openPage: const AddTransactionPage(
              routesToPopAfterDelete: RoutesToPopAfterDelete.None,
            ),
          ),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsetsDirectional.symmetric(
                  horizontal: getHorizontalPaddingConstrained(context)),
              child: AnimatedBuilder(
                animation: _animationControllerSearch,
                builder: (_, child) {
                  return Transform.translate(
                    offset: Offset(
                        0, 6.5 - 6.5 * (_animationControllerSearch.value)),
                    child: child,
                  );
                },
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final bool hasQuery = searchFilters.searchQuery != null &&
                        searchFilters.searchQuery!.trim().isNotEmpty;
                    final bool hasDateFilter =
                        searchFilters.dateTimeRange != null;
                    final bool hasCustomFilters = !searchFilters.isClear(
                      ignoreDateTimeRange: true,
                      ignoreSearchQuery: true,
                    );
                    final bool hasCustomSort = searchFilters.sortOption !=
                            TransactionSortOption.dateCreated ||
                        searchFilters.sortAscending != false;

                    final Widget textInput = TextInput(
                      controller: searchInputController,
                      autoFocus: true,
                      labelText: "search-placeholder".tr(),
                      icon: hasQuery
                          ? (appStateSettings["outlinedIcons"]
                              ? Icons.close_outlined
                              : Icons.close_rounded)
                          : (appStateSettings["outlinedIcons"]
                              ? Icons.search_outlined
                              : Icons.search_rounded),
                      iconOnTap: hasQuery
                          ? () {
                              searchInputController.clear();
                              setState(() {
                                searchFilters.searchQuery = "";
                              });
                            }
                          : null,
                      onSubmitted: (value) {
                        setState(() {
                          searchFilters.searchQuery = value;
                        });
                      },
                      onChanged: (value) {
                        _debouncer.run(() {
                          if (!mounted) return;
                          if (searchFilters.searchQuery != value) {
                            setState(() {
                              searchFilters.searchQuery = value;
                            });
                          }
                        });
                      },
                      padding: const EdgeInsetsDirectional.all(0),
                    );

                    final Widget aiButton = ButtonIcon(
                      onTap: () {
                        openAskAiBottomSheet(context);
                      },
                      icon: Icons.auto_awesome_rounded,
                    );

                    final IconData dateIcon = appStateSettings["outlinedIcons"]
                        ? Icons.calendar_month_outlined
                        : Icons.calendar_month_rounded;
                    final IconData filterIcon =
                        appStateSettings["outlinedIcons"]
                            ? Icons.filter_alt_outlined
                            : Icons.filter_alt_rounded;
                    final IconData sortIcon = appStateSettings["outlinedIcons"]
                        ? Icons.sort_outlined
                        : Icons.sort_rounded;

                    if (constraints.maxWidth >= 460) {
                      return Row(
                        children: [
                          const SizedBox(width: 20),
                          Expanded(child: textInput),
                          const SizedBox(width: 7),
                          Builder(builder: (context) {
                            // Wrap in a builder to prevent entire page from reloading with popup
                            return AnimatedSwitcher(
                              duration: const Duration(milliseconds: 500),
                              child: ButtonIcon(
                                key: ValueKey((!hasDateFilter).toString()),
                                color: !hasDateFilter
                                    ? null
                                    : Theme.of(context)
                                        .colorScheme
                                        .tertiaryContainer,
                                iconColor: !hasDateFilter
                                    ? null
                                    : Theme.of(context)
                                        .colorScheme
                                        .onTertiaryContainer,
                                onTap: () {
                                  selectDateRange(context);
                                },
                                icon: dateIcon,
                              ),
                            );
                          }),
                          const SizedBox(width: 7),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 500),
                            child: ButtonIcon(
                              key: ValueKey(!hasCustomFilters),
                              color: !hasCustomFilters
                                  ? null
                                  : Theme.of(context)
                                      .colorScheme
                                      .tertiaryContainer,
                              iconColor: !hasCustomFilters
                                  ? null
                                  : Theme.of(context)
                                      .colorScheme
                                      .onTertiaryContainer,
                              onTap: () {
                                selectFilters(context);
                              },
                              icon: filterIcon,
                            ),
                          ),
                          const SizedBox(width: 7),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 500),
                            child: ButtonIcon(
                              key: ValueKey(
                                "${searchFilters.sortOption}_${searchFilters.sortAscending}",
                              ),
                              color: !hasCustomSort
                                  ? null
                                  : Theme.of(context)
                                      .colorScheme
                                      .tertiaryContainer,
                              iconColor: !hasCustomSort
                                  ? null
                                  : Theme.of(context)
                                      .colorScheme
                                      .onTertiaryContainer,
                              onTap: () {
                                selectSort(context);
                              },
                              icon: sortIcon,
                            ),
                          ),
                          const SizedBox(width: 7),
                          aiButton,
                          const SizedBox(width: 15),
                        ],
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const SizedBox(width: 16),
                            Expanded(child: textInput),
                            const SizedBox(width: 8),
                            aiButton,
                            const SizedBox(width: 16),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 16,
                          ),
                          child: Row(
                            children: [
                              Builder(builder: (context) {
                                return _SearchActionPill(
                                  label: "Date",
                                  icon: dateIcon,
                                  isActive: hasDateFilter,
                                  onTap: () => selectDateRange(context),
                                );
                              }),
                              const SizedBox(width: 8),
                              _SearchActionPill(
                                label: "filters".tr().capitalizeFirst,
                                icon: filterIcon,
                                isActive: hasCustomFilters,
                                onTap: () => selectFilters(context),
                              ),
                              const SizedBox(width: 8),
                              _SearchActionPill(
                                label: "sort".tr().capitalizeFirst,
                                icon: sortIcon,
                                isActive: hasCustomSort,
                                onTap: () => selectSort(context),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          const SliverToBoxAdapter(
            child: SizedBox(height: 13),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsetsDirectional.symmetric(
                  horizontal: getHorizontalPaddingConstrained(context)),
              child: AppliedFilterChips(
                searchFilters: searchFilters,
                openFiltersSelection: () {
                  selectFilters(context);
                },
                clearSearchFilters: clearSearchFilters,
                //openSelectDate: () => selectDateRange(context),
              ),
            ),
          ),
          Builder(builder: (context) {
            Widget dateRangeWidget = Tappable(
              borderRadius: 10,
              onTap: () {
                selectDateRange(context);
              },
              color: Colors.transparent,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: 10,
                  end: 10,
                  top: 10,
                  bottom: 8,
                ),
                child: TextFont(
                  text: searchFilters.dateTimeRange == null
                      ? "all-time".tr()
                      : "${getWordedDateShortMore(
                              searchFilters.dateTimeRange?.start ??
                                  DateTime.now(),
                              includeYear: true)} – ${getWordedDateShortMore(
                              searchFilters.dateTimeRange?.end ??
                                  DateTime.now(),
                              includeYear: true)}",
                  fontSize: 13,
                  textAlign: TextAlign.center,
                  textColor: getColor(context, "textLight"),
                ),
              ),
            );
            return TransactionEntries(
              renderType:
                  appStateSettings["appAnimations"] != AppAnimations.all.index
                      ? TransactionEntriesRenderType.sliversNotSticky
                      : TransactionEntriesRenderType.slivers,
              null, null,
              listID: "TransactionsSearch",
              noResultsMessage: "no-transactions-found".tr(),
              noSearchResultsVariation: true,
              searchFilters: searchFilters,
              // limit: 250,
              noResultsExtraWidget: dateRangeWidget,
              totalCashFlowExtraWidget: Transform.translate(
                  offset: const Offset(0, -15), child: dateRangeWidget),
              showTotalCashFlow: true,
            );
          }),
          // TransactionEntries(
          //   simpleListRender: true,
          //   null, null,
          //   listID: "TransactionsSearch",
          //   noResultsMessage: "no-transactions-found".tr(),
          //   noSearchResultsVariation: true,
          //   searchFilters: searchFilters,
          //   // limit: 250,
          //   showTotalCashFlow: true,
          //   extraCashFlowInformation: getWordedDateShortMore(
          //           searchFilters.dateTimeRange?.start ?? DateTime.now(),
          //           includeYear: true) +
          //       " - " +
          //       getWordedDateShortMore(
          //           searchFilters.dateTimeRange?.end ?? DateTime.now(),
          //           includeYear: true),
          //   onTapCashFlow: () {
          //     selectDateRange(context);
          //   },
          // ),
          const SliverToBoxAdapter(
            child: SizedBox(height: 50),
          ),
        ],
        selectedTransactionsAppBar: const SelectedTransactionsAppBar(
          pageID: "TransactionsSearch",
        ),
      ),
      builder: (context, _, child) {
        final bool hasSelection =
            (globalSelectedID.value["TransactionsSearch"] ?? []).isNotEmpty;
        return PopScope(
          canPop: !hasSelection,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && hasSelection) {
              globalSelectedID.value["TransactionsSearch"] = [];
              globalSelectedID.notifyListeners();
            }
          },
          child: child!,
        );
      },
    );
  }
}

class AppliedFilterChip extends StatelessWidget {
  const AppliedFilterChip({
    required this.label,
    required this.openFiltersSelection,
    this.icon,
    this.customBorderColor,
    super.key,
  });
  final Color? customBorderColor;
  final String label;
  final IconData? icon;
  final Function openFiltersSelection;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 4),
      child: Tappable(
        onTap: () {
          openFiltersSelection();
        },
        borderRadius: 20,
        color: appStateSettings["materialYou"]
            ? Theme.of(context)
                .colorScheme
                .secondaryContainer
                .withValues(alpha: 0.55)
            : Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withValues(alpha: 0.65),
        child: Container(
          padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 13, vertical: 6.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadiusDirectional.circular(20),
            border: Border.all(
              color: customBorderColor == null
                  ? Theme.of(context).colorScheme.secondaryContainer
                  : customBorderColor!.withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            children: [
              icon == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsetsDirectional.only(end: 5),
                      child: Icon(icon, size: 18),
                    ),
              TextFont(
                text: label,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchActionPill extends StatelessWidget {
  const _SearchActionPill({
    required this.label,
    required this.icon,
    required this.isActive,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final Color bgColor = isActive
        ? colorScheme.tertiaryContainer
        : (appStateSettings["materialYou"]
            ? colorScheme.secondaryContainer.withValues(alpha: 0.55)
            : colorScheme.surfaceContainerHighest.withValues(alpha: 0.65));
    final Color fgColor =
        isActive ? colorScheme.onTertiaryContainer : colorScheme.onSurface;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isActive
              ? colorScheme.tertiary.withValues(alpha: 0.5)
              : colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 12,
              vertical: 7,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: fgColor),
                const SizedBox(width: 6),
                TextFont(
                  text: label,
                  fontSize: 13,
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
