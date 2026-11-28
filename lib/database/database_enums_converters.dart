part of 'tables.dart';

enum BudgetReoccurence { custom, daily, weekly, monthly, yearly }

enum TransactionSpecialType {
  upcoming,
  subscription,
  repetitive,
  credit, //lent, withdraw, owed
  debt, //borrowed, deposit, owe
}

enum ObjectiveType {
  goal,
  loan, //income==true ? lent (loan) : borrowed
}

enum SharedOwnerMember {
  owner,
  member,
}

enum ExpenseIncome {
  income,
  expense,
}

enum PaidStatus {
  paid,
  notPaid,
  skipped,
}

// You should explain what each one does to the user in ViewBudgetTransactionFilterInfo
// Implement the default and behavior here: onlyShowIfFollowsFilters
// Also add the default to the onboarding page budget creation: OnBoardingPageBodyState
enum BudgetTransactionFilters {
  addedToOtherBudget,
  sharedToOtherBudget,
  includeIncome, //disabled by default (as set by the function below: isFilterSelectedWithDefaults -> offByDefault)
  includeDebtAndCredit, //disabled by default (as set by the function below:isFilterSelectedWithDefaults ->  offByDefault)
  addedToObjective,
  defaultBudgetTransactionFilters, //if default is in the list, use the default behavior
  includeBalanceCorrection, //disabled by default
}

enum HomePageWidgetDisplay {
  WalletSwitcher,
  WalletList,
  NetWorth,
  AllSpendingSummary, //Income/Expense homescreen
  PieChart,
}

List<HomePageWidgetDisplay> defaultWalletHomePageWidgetDisplay = [
  HomePageWidgetDisplay.WalletSwitcher,
  HomePageWidgetDisplay.WalletList,
];

bool isFilterSelectedWithDefaults(
    List<BudgetTransactionFilters>? filters, BudgetTransactionFilters filter) {
  if (filters == null) return true;

  List<BudgetTransactionFilters> offByDefault = [
    BudgetTransactionFilters.includeIncome,
    BudgetTransactionFilters.includeDebtAndCredit,
    BudgetTransactionFilters.includeBalanceCorrection,
  ];

  if (filters
      .contains(BudgetTransactionFilters.defaultBudgetTransactionFilters)) {
    if (offByDefault.contains(filter)) {
      return false;
    }
    return true;
  } else {
    return filters.contains(filter);
  }
}

enum ThemeSetting { dark, light }

enum MethodAdded {
  email,
  shared,
  csv,
  preview,
  appLink,
}

enum SharedStatus { waiting, shared, error }

class IntListInColumnConverter extends TypeConverter<List<int>, String> {
  const IntListInColumnConverter();
  @override
  List<int> fromSql(String stringFromDb) {
    return List<int>.from(json.decode(stringFromDb));
  }

  @override
  String toSql(List<int> ints) {
    return json.encode(ints);
  }
}

class BudgetTransactionFiltersListInColumnConverter
    extends TypeConverter<List<BudgetTransactionFilters>, String> {
  const BudgetTransactionFiltersListInColumnConverter();
  @override
  List<BudgetTransactionFilters> fromSql(String stringFromDb) {
    List<int> ints = List<int>.from(json.decode(stringFromDb));
    List<BudgetTransactionFilters> filters = ints
        .where((i) => i >= 0 && i < BudgetTransactionFilters.values.length)
        .map((i) => BudgetTransactionFilters.values[i])
        .toList();
    return filters;
  }

  @override
  String toSql(List<BudgetTransactionFilters> filters) {
    List<int> ints = filters.map((filter) => filter.index).toList();
    return json.encode(ints);
  }
}

class HomePageWidgetDisplayListInColumnConverter
    extends TypeConverter<List<HomePageWidgetDisplay>, String> {
  const HomePageWidgetDisplayListInColumnConverter();
  @override
  List<HomePageWidgetDisplay> fromSql(String stringFromDb) {
    List<int> ints = List<int>.from(json.decode(stringFromDb));
    List<HomePageWidgetDisplay> widgetDisplays = ints
        .where((i) => i >= 0 && i < HomePageWidgetDisplay.values.length)
        .map((i) => HomePageWidgetDisplay.values[i])
        .toList();
    return widgetDisplays;
  }

  @override
  String toSql(List<HomePageWidgetDisplay> filters) {
    List<int> ints = filters.map((filter) => filter.index).toList();
    return json.encode(ints);
  }
}

class StringListInColumnConverter extends TypeConverter<List<String>, String> {
  const StringListInColumnConverter();
  @override
  List<String> fromSql(String stringFromDb) {
    List<dynamic> dynamicList = List<dynamic>.from(json.decode(stringFromDb));
    List<String> stringList =
        dynamicList.map((dynamic item) => item.toString()).toList();
    return stringList;
  }

  @override
  String toSql(List<String> strings) {
    return json.encode(strings);
  }
}

class DoubleListInColumnConverter extends TypeConverter<List<double>, String> {
  const DoubleListInColumnConverter();
  @override
  List<double> fromSql(String stringFromDb) {
    return List<double>.from(json.decode(stringFromDb));
  }

  @override
  String toSql(List<double> doubles) {
    return json.encode(doubles);
  }
}

enum DeleteLogType {
  TransactionWallet,
  TransactionCategory,
  Budget,
  CategoryBudgetLimit,
  Transaction,
  TransactionAssociatedTitle,
  ScannerTemplate,
  Objective,
  Unused, // Was for the scanner template, but is now unused
}

enum UpdateLogType {
  TransactionWallet,
  TransactionCategory,
  Budget,
  CategoryBudgetLimit,
  Transaction,
  TransactionAssociatedTitle,
  ScannerTemplate,
  Objective,
  Unused, // Was for the scanner template, but is now unused
}
