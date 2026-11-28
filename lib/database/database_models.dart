part of 'tables.dart';

class TransactionWithCategory {
  final TransactionCategory category;
  final Transaction transaction;
  final TransactionWallet? wallet;
  final Budget? budget;
  final Objective? objective;
  final TransactionCategory? subCategory;
  final Objective? objectiveLoan;
  TransactionWithCategory({
    required this.category,
    required this.transaction,
    this.wallet,
    this.budget,
    this.objective,
    this.subCategory,
    required this.objectiveLoan,
  });
}

class TransactionActivityLog {
  final DateTime dateTime;
  final Transaction? transaction;
  final TransactionWithCategory? transactionWithCategory;
  final DeleteLog? deleteLog;

  TransactionActivityLog({
    required this.dateTime,
    required this.transaction,
    this.transactionWithCategory,
    this.deleteLog,
  });
}

class CategoryWithDetails {
  final TransactionCategory category;
  final int? numberTransactions;
  CategoryWithDetails({
    required this.category,
    this.numberTransactions,
  });
}

class WalletWithDetails {
  final TransactionWallet wallet;
  final double? totalSpent;
  final int? numberTransactions;
  WalletWithDetails({
    required this.wallet,
    this.totalSpent,
    this.numberTransactions,
  });
}

class AllWallets {
  final List<TransactionWallet> list;
  final Map<String, TransactionWallet> indexedByPk;
  AllWallets({required this.list, required this.indexedByPk});

  bool allContainSameCurrency() {
    if (list.isEmpty) {
      return false;
    }
    final String? firstCurrency = list.first.currency;
    return list.every((wallet) => wallet.currency == firstCurrency);
  }

  bool containsMultipleAccountsWithSameCurrency() {
    if (list.isEmpty) {
      return false;
    }

    final Set<String> uniqueCurrencies = {};

    for (TransactionWallet wallet in list) {
      final String? currency = wallet.currency;

      if (uniqueCurrencies.contains(currency)) {
        return true;
      } else {
        uniqueCurrencies.add(currency!);
      }
    }

    return false;
  }
}

class SelectedWalletPk with ChangeNotifier {
  String selectedWalletPk;
  SelectedWalletPk({required this.selectedWalletPk});
}

class CategoryWithTotal {
  final TransactionCategory category;
  final CategoryBudgetLimit? categoryBudgetLimit;
  final double total;
  final int transactionCount;

  CategoryWithTotal({
    required this.category,
    required this.total,
    this.transactionCount = 0,
    this.categoryBudgetLimit,
  });

  @override
  String toString() {
    return 'CategoryWithTotal {'
        'category: ${category.name}, '
        'total: $total, '
        '}';
  }

  CategoryWithTotal copyWith({
    TransactionCategory? category,
    CategoryBudgetLimit? categoryBudgetLimit,
    double? total,
    int? transactionCount,
  }) {
    return CategoryWithTotal(
      category: category ?? this.category,
      categoryBudgetLimit: categoryBudgetLimit ?? this.categoryBudgetLimit,
      total: total ?? this.total,
      transactionCount: transactionCount ?? this.transactionCount,
    );
  }
}

class TotalWithCount {
  final double total;
  final int count;

  TotalWithCount({required this.total, required this.count});

  @override
  String toString() {
    return 'TotalWithCount(total: $total, count: $count)';
  }
}

class TransactionWithCount {
  final Transaction transaction;
  final int count;

  TransactionWithCount({required this.transaction, required this.count});

  @override
  String toString() {
    return 'TransactionWithCount(transaction: $transaction, count: $count)';
  }
}

class EarliestLatestDateTime {
  final DateTime earliest;
  final DateTime latest;

  EarliestLatestDateTime({required this.earliest, required this.latest});

  @override
  String toString() {
    return 'EarliestLatestDateTime(earliest: $earliest, latest: $latest)';
  }
}

enum TitleType {
  TitleExists,
  CategoryName,
  SubCategoryName,
  PartialTitleExists,
}

class TransactionAssociatedTitleWithCategory {
  final TransactionAssociatedTitle title;
  final TransactionCategory category;
  final TitleType type;
  final String? partialTitleString;

  TransactionAssociatedTitleWithCategory({
    required this.type,
    required this.title,
    required this.category,
    this.partialTitleString,
  });

  @override
  String toString() {
    return 'TransactionAssociatedTitleWithCategory(type: $type, title: $title, category: $category, partialTitleString: $partialTitleString)';
  }
}
