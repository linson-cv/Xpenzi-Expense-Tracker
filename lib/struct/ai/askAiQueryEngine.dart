import 'dart:convert';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/struct/ai/aiManager.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

enum AiAggregationType {
  sum,
  max,
  min,
  avg,
  count,
  topCategories,
}

enum AiSortBy {
  dateDesc,
  amountDesc,
  amountAsc,
}

/// Structured query plan extracted from the user's natural language question.
class AiQueryParsedFilter {
  final String? intentDescription;
  final DateTime? startDate;
  final DateTime? endDate;
  final String? categoryName;
  final String? walletName;
  final String? searchQuery;
  final bool? isIncome;
  final double? minAmount;
  final double? maxAmount;
  final AiAggregationType aggregation;
  final AiSortBy sortBy;

  const AiQueryParsedFilter({
    this.intentDescription,
    this.startDate,
    this.endDate,
    this.categoryName,
    this.walletName,
    this.searchQuery,
    this.isIncome,
    this.minAmount,
    this.maxAmount,
    this.aggregation = AiAggregationType.sum,
    this.sortBy = AiSortBy.dateDesc,
  });

  bool get hasAnyFilter =>
      startDate != null ||
      endDate != null ||
      (categoryName != null && categoryName!.trim().isNotEmpty) ||
      (walletName != null && walletName!.trim().isNotEmpty) ||
      (searchQuery != null && searchQuery!.trim().isNotEmpty) ||
      isIncome != null ||
      minAmount != null ||
      maxAmount != null ||
      aggregation == AiAggregationType.topCategories;

  factory AiQueryParsedFilter.fromMap(Map<String, dynamic> map) {
    DateTime? sDate;
    DateTime? eDate;
    if (map["startDate"] != null) {
      sDate = DateTime.tryParse(map["startDate"].toString());
    }
    if (map["endDate"] != null) {
      eDate = DateTime.tryParse(map["endDate"].toString());
    }

    final aggRaw = map["aggregation"]?.toString().toLowerCase().trim();
    final aggregation = switch (aggRaw) {
      "max" || "biggest" || "largest" || "highest" => AiAggregationType.max,
      "min" || "smallest" || "lowest" => AiAggregationType.min,
      "avg" || "average" => AiAggregationType.avg,
      "count" => AiAggregationType.count,
      "top_categories" ||
      "topcategories" ||
      "breakdown" ||
      "by_category" =>
        AiAggregationType.topCategories,
      _ => AiAggregationType.sum,
    };

    final sortRaw = map["sortBy"]?.toString().toLowerCase().trim();
    final sortBy = switch (sortRaw) {
      "amount_desc" => AiSortBy.amountDesc,
      "amount_asc" => AiSortBy.amountAsc,
      _ => (aggregation == AiAggregationType.max ||
              aggregation == AiAggregationType.topCategories)
          ? AiSortBy.amountDesc
          : aggregation == AiAggregationType.min
              ? AiSortBy.amountAsc
              : AiSortBy.dateDesc,
    };

    return AiQueryParsedFilter(
      intentDescription: map["intent"]?.toString(),
      startDate: sDate,
      endDate: eDate,
      categoryName: _nullIfEmpty(map["category"]?.toString()),
      walletName: _nullIfEmpty(map["wallet"]?.toString()),
      searchQuery: _nullIfEmpty(map["searchQuery"]?.toString()),
      isIncome: map["isIncome"] is bool ? map["isIncome"] as bool : null,
      minAmount: _parsePositiveAmount(map["minAmount"]),
      maxAmount: _parsePositiveAmount(map["maxAmount"]),
      aggregation: aggregation,
      sortBy: sortBy,
    );
  }

  static double? _parsePositiveAmount(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble().abs();
    return double.tryParse(value.toString().trim())?.abs();
  }

  static String? _nullIfEmpty(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == "null") return null;
    return trimmed;
  }
}

/// Comprehensive result of a natural-language query containing summarized totals,
/// instant accurate explanation, and direct transaction references.
class AiQueryResult {
  final String answer;
  final double totalAmount;
  final int transactionCount;
  final List<TransactionWithCategory> transactions;
  final SearchFilters searchFilters;
  final String? categoryName;
  final DateTimeRange? dateRange;

  const AiQueryResult({
    required this.answer,
    required this.totalAmount,
    required this.transactionCount,
    required this.transactions,
    required this.searchFilters,
    this.categoryName,
    this.dateRange,
  });
}

/// Hybrid on-device AI search engine:
/// 1. Fast local parser handles common date/polarity/aggregation queries in <20ms.
/// 2. Single-pass LLM query planner (only when needed) extracts structured filters.
/// 3. Executes strict on-device SQLite queries via Drift with multi-currency conversion.
/// 4. Formats exact, deterministic answers locally with zero second-roundtrip latency.
class AskAiQueryEngine {
  static final AskAiQueryEngine _instance = AskAiQueryEngine._internal();
  factory AskAiQueryEngine() => _instance;
  AskAiQueryEngine._internal();

  Future<AiQueryResult> executeQuery({
    required String query,
    required BuildContext context,
  }) async {
    final now = DateTime.now();

    // 1. Fetch live categories and wallets for semantic matching
    final allCategories = await _loadAllCategories();
    final categoryNames = allCategories.map((c) => c.name).toSet().toList();

    AllWallets? allWallets;
    try {
      allWallets = Provider.of<AllWallets>(context, listen: false);
    } catch (_) {}

    final List<TransactionWallet> wallets =
        allWallets?.list ?? await _loadAllWallets();
    final walletNames = appStateSettings["aiShareAccountNames"] == false
        ? <String>[]
        : wallets.map((w) => w.name).toSet().toList();

    // 2. Hybrid orchestrator: compute local hints as fallback, but let AI
    // plan natural-language queries flexibly whenever configured.
    final localHint = _tryLocalParse(query, now, allCategories, wallets);

    AiQueryParsedFilter parsedFilter;
    if (aiManager.isConfigured()) {
      final aiFilter = await _extractQueryIntent(
        query: query,
        now: now,
        categoryNames: categoryNames,
        walletNames: walletNames,
      );
      parsedFilter = aiFilter.hasAnyFilter
          ? _mergeFilters(aiFilter, localHint.filter)
          : localHint.filter;
      if (!parsedFilter.hasAnyFilter) {
        throw Exception(
          "Could not understand that query. Try including a timeframe, category, account, or keyword (e.g. \"spent this month\" or \"groceries last week\").",
        );
      }
    } else if (localHint.filter.hasAnyFilter) {
      parsedFilter = localHint.filter;
    } else {
      throw Exception(
        "This complex question requires an AI provider. Add an API key in AI Settings, or ask by timeframe/category (e.g. \"spent last month\", \"biggest expense this week\", or \"groceries this month\").",
      );
    }

    // 3. Resolve matched Category / Subcategory, Wallet, and cross-check
    // searchQuery against wallet/category names so e.g. "pluxee" -> walletPk.
    TransactionCategory? matchedCategory = _resolveCategory(
      categoryName: parsedFilter.categoryName,
      allCategories: allCategories,
    );
    String? matchedWalletPk = _resolveWalletPk(
      walletName: parsedFilter.walletName,
      wallets: wallets,
    );
    String? effectiveSearchQuery = parsedFilter.searchQuery;
    if (matchedWalletPk == null && effectiveSearchQuery != null) {
      final String? searchMatchedWalletPk = _resolveWalletPk(
        walletName: effectiveSearchQuery,
        wallets: wallets,
      );
      if (searchMatchedWalletPk != null) {
        matchedWalletPk = searchMatchedWalletPk;
        effectiveSearchQuery = null;
      }
    }

    // 4. Construct SearchFilters for local SQLite query
    final dateRange = _resolveDateRange(
      startDate: parsedFilter.startDate,
      endDate: parsedFilter.endDate,
      now: now,
    );

    final bool isSubcategory =
        matchedCategory != null && matchedCategory.mainCategoryPk != null;

    final searchFilters = SearchFilters(
      dateTimeRange: dateRange,
      walletPks: matchedWalletPk != null ? [matchedWalletPk] : [],
      categoryPks: (matchedCategory != null && !isSubcategory)
          ? [matchedCategory.categoryPk]
          : [],
      subcategoryPks: isSubcategory ? [matchedCategory.categoryPk] : [],
      searchQuery: effectiveSearchQuery,
      expenseIncome: parsedFilter.isIncome == true
          ? [ExpenseIncome.income]
          : parsedFilter.isIncome == false
              ? [ExpenseIncome.expense]
              : [],
    );

    // 6. Query Drift SQLite locally (filtering paid == true and excluding balance corrections)
    List<TransactionWithCategory> matchingTransactions =
        await _fetchMatchingTransactions(
      searchFilters,
      includeBalanceCorrections: matchedCategory?.categoryPk == "0",
    );

    // Helper to convert transaction amount to primary currency
    double normalizedAmount(Transaction tx) {
      final ratio = allWallets != null
          ? amountRatioToPrimaryCurrencyGivenPk(allWallets, tx.walletFk)
          : 1.0;
      return tx.amount.abs() * ratio;
    }

    // 6b. Apply positive amount thresholds in Dart on multi-currency normalized values
    if (parsedFilter.minAmount != null || parsedFilter.maxAmount != null) {
      matchingTransactions = matchingTransactions.where((item) {
        final amt = normalizedAmount(item.transaction);
        if (parsedFilter.minAmount != null && amt < parsedFilter.minAmount!) {
          return false;
        }
        if (parsedFilter.maxAmount != null && amt > parsedFilter.maxAmount!) {
          return false;
        }
        return true;
      }).toList();
    }

    // 7. Sort transactions if requested (e.g. biggest/smallest expense, top categories)
    if (parsedFilter.sortBy == AiSortBy.amountDesc) {
      matchingTransactions.sort(
        (a, b) => normalizedAmount(b.transaction)
            .compareTo(normalizedAmount(a.transaction)),
      );
    } else if (parsedFilter.sortBy == AiSortBy.amountAsc) {
      matchingTransactions.sort(
        (a, b) => normalizedAmount(a.transaction)
            .compareTo(normalizedAmount(b.transaction)),
      );
    }

    // 8. Compute exact aggregate metric locally
    double metricAmount = 0.0;
    if (matchingTransactions.isNotEmpty) {
      switch (parsedFilter.aggregation) {
        case AiAggregationType.sum:
        case AiAggregationType.count:
        case AiAggregationType.topCategories:
          for (final item in matchingTransactions) {
            metricAmount += normalizedAmount(item.transaction);
          }
          break;
        case AiAggregationType.max:
          metricAmount = normalizedAmount(matchingTransactions.first.transaction);
          break;
        case AiAggregationType.min:
          metricAmount = normalizedAmount(matchingTransactions.first.transaction);
          break;
        case AiAggregationType.avg:
          double sum = 0.0;
          for (final item in matchingTransactions) {
            sum += normalizedAmount(item.transaction);
          }
          metricAmount = sum / matchingTransactions.length;
          break;
      }
    }

    final formattedMetric = _formatMoney(allWallets, metricAmount);

    // 9. Format exact, instant answer locally (no 2nd LLM round-trip)
    final answer = _formatLocalAnswer(
      parsedFilter: parsedFilter,
      formattedAmount: formattedMetric,
      transactions: matchingTransactions,
      dateRange: dateRange,
      allWallets: allWallets,
      normalizedAmount: normalizedAmount,
    );

    return AiQueryResult(
      answer: answer,
      totalAmount: metricAmount,
      transactionCount: matchingTransactions.length,
      transactions: matchingTransactions,
      searchFilters: searchFilters,
      categoryName: parsedFilter.categoryName,
      dateRange: dateRange,
    );
  }

  _LocalParseResult _tryLocalParse(
    String query,
    DateTime now,
    List<TransactionCategory> allCategories,
    List<TransactionWallet> wallets,
  ) {
    final lower = query.toLowerCase().trim();
    final tokens = lower
        .replaceAll(RegExp(r'[^\w\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    // Detect polarity
    bool? isIncome;
    const expenseWords = {
      'spend',
      'spent',
      'spending',
      'expense',
      'expenses',
      'paid',
      'pay',
      'cost',
      'costs',
      'bought',
      'purchase',
      'purchases',
    };
    const incomeWords = {
      'income',
      'earn',
      'earned',
      'earning',
      'earnings',
      'salary',
      'received',
      'deposit',
      'deposits',
      'made',
    };
    if (tokens.any(expenseWords.contains)) {
      isIncome = false;
    } else if (tokens.any(incomeWords.contains)) {
      isIncome = true;
    }

    // Detect aggregation
    AiAggregationType aggregation = AiAggregationType.sum;
    AiSortBy sortBy = AiSortBy.dateDesc;
    final bool isTopCategories = lower.contains('top categories') ||
        lower.contains('most spent') ||
        lower.contains('spend the most') ||
        lower.contains('spent the most') ||
        lower.contains('where did my money go') ||
        lower.contains('breakdown') ||
        lower.contains('by category');

    if (isTopCategories) {
      aggregation = AiAggregationType.topCategories;
      sortBy = AiSortBy.amountDesc;
      if (isIncome == null &&
          (lower.contains('most spent') ||
              lower.contains('spend the most') ||
              lower.contains('spent the most') ||
              lower.contains('where did my money go') ||
              lower.contains('top spending'))) {
        isIncome = false;
      }
    } else if (tokens.any((t) => const {
          'biggest',
          'largest',
          'highest',
          'max',
          'maximum',
          'top',
        }.contains(t)) ||
        lower.contains('most expensive')) {
      aggregation = AiAggregationType.max;
      sortBy = AiSortBy.amountDesc;
    } else if (tokens.any((t) => const {
          'smallest',
          'lowest',
          'cheapest',
          'min',
          'minimum',
        }.contains(t))) {
      aggregation = AiAggregationType.min;
      sortBy = AiSortBy.amountAsc;
    } else if (tokens.any((t) => const {'average', 'avg', 'mean'}.contains(t))) {
      aggregation = AiAggregationType.avg;
    } else if (lower.contains('how many') || tokens.contains('count')) {
      aggregation = AiAggregationType.count;
    }

    // Detect common date ranges
    DateTime? startDate;
    DateTime? endDate;
    String? matchedDatePhrase;
    bool hasExplicitTimeframe = false;

    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);

    if (lower.contains('today')) {
      startDate = todayStart;
      endDate = todayEnd;
      matchedDatePhrase = 'today';
      hasExplicitTimeframe = true;
    } else if (lower.contains('yesterday')) {
      final y = todayStart.subtract(const Duration(days: 1));
      startDate = y;
      endDate = DateTime(y.year, y.month, y.day, 23, 59, 59);
      matchedDatePhrase = 'yesterday';
      hasExplicitTimeframe = true;
    } else if (lower.contains('this week')) {
      final monday = todayStart.subtract(Duration(days: now.weekday - 1));
      startDate = monday;
      endDate = todayEnd;
      matchedDatePhrase = 'this week';
      hasExplicitTimeframe = true;
    } else if (lower.contains('last week')) {
      final thisMonday = todayStart.subtract(Duration(days: now.weekday - 1));
      final lastMonday = thisMonday.subtract(const Duration(days: 7));
      final lastSunday = thisMonday.subtract(const Duration(seconds: 1));
      startDate = lastMonday;
      endDate = lastSunday;
      matchedDatePhrase = 'last week';
      hasExplicitTimeframe = true;
    } else if (lower.contains('this month')) {
      startDate = DateTime(now.year, now.month, 1);
      endDate = todayEnd;
      matchedDatePhrase = 'this month';
      hasExplicitTimeframe = true;
    } else if (lower.contains('last month')) {
      final firstOfThisMonth = DateTime(now.year, now.month, 1);
      final lastOfPrevMonth =
          firstOfThisMonth.subtract(const Duration(seconds: 1));
      startDate = DateTime(lastOfPrevMonth.year, lastOfPrevMonth.month, 1);
      endDate = lastOfPrevMonth;
      matchedDatePhrase = 'last month';
      hasExplicitTimeframe = true;
    } else if (lower.contains('this year')) {
      startDate = DateTime(now.year, 1, 1);
      endDate = todayEnd;
      matchedDatePhrase = 'this year';
      hasExplicitTimeframe = true;
    } else if (lower.contains('last year')) {
      startDate = DateTime(now.year - 1, 1, 1);
      endDate = DateTime(now.year - 1, 12, 31, 23, 59, 59);
      matchedDatePhrase = 'last year';
      hasExplicitTimeframe = true;
    } else if (lower.contains('all time')) {
      matchedDatePhrase = 'all time';
      hasExplicitTimeframe = true;
    } else if (RegExp(r'\bever\b').hasMatch(lower)) {
      matchedDatePhrase = 'ever';
      hasExplicitTimeframe = true;
    } else {
      final lastNDaysMatch = RegExp(r'last\s+(\d+)\s+days?').firstMatch(lower);
      if (lastNDaysMatch != null) {
        final days = int.tryParse(lastNDaysMatch.group(1) ?? '');
        if (days != null && days > 0 && days <= 3650) {
          startDate = todayStart.subtract(Duration(days: days - 1));
          endDate = todayEnd;
          matchedDatePhrase = lastNDaysMatch.group(0);
          hasExplicitTimeframe = true;
        }
      } else {
        final monthMatch = RegExp(
          r'\b(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)(?:\s+(\d{4}))?\b',
        ).firstMatch(lower);
        if (monthMatch != null) {
          final monthNum = _monthNameToNumber(monthMatch.group(1)!);
          if (monthNum != null) {
            final explicitYear = monthMatch.group(2) != null
                ? int.tryParse(monthMatch.group(2)!)
                : null;
            final year = explicitYear ??
                (monthNum > now.month ? now.year - 1 : now.year);
            startDate = DateTime(year, monthNum, 1);
            endDate = DateTime(year, monthNum + 1, 0, 23, 59, 59);
            matchedDatePhrase = monthMatch.group(0);
            hasExplicitTimeframe = true;
          }
        }
      }
    }

    // Check if remaining words are just filler (or exact category/wallet match)
    String remaining = lower;
    if (matchedDatePhrase != null) {
      remaining = remaining.replaceAll(
        RegExp(r'\b' + RegExp.escape(matchedDatePhrase) + r'\b'),
        ' ',
      );
    }
    const fillerWords = {
      'how',
      'much',
      'many',
      'did',
      'do',
      'does',
      'i',
      'my',
      'me',
      'was',
      'were',
      'is',
      'are',
      'the',
      'a',
      'an',
      'in',
      'on',
      'at',
      'for',
      'to',
      'of',
      'from',
      'with',
      'using',
      'via',
      'total',
      'all',
      'show',
      'get',
      'what',
      'whats',
      'what\'s',
      'where',
      'go',
      'money',
      'transactions',
      'transaction',
      'biggest',
      'largest',
      'highest',
      'most',
      'expensive',
      'smallest',
      'lowest',
      'cheapest',
      'average',
      'avg',
      'mean',
      'count',
      'number',
      'top',
      'categories',
      'category',
      'breakdown',
      'by',
      'ever',
      ...expenseWords,
      ...incomeWords,
    };
    final residualTokens = remaining
        .replaceAll(RegExp(r'[^\w\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty && !fillerWords.contains(t))
        .toList();

    // If remaining tokens match a category, wallet, or keyword, resolve locally
    String? matchedCategoryName;
    String? matchedWalletName;
    String? matchedSearchQuery;
    if (residualTokens.isNotEmpty) {
      final residualPhrase = residualTokens.join(' ');
      final exactCat = allCategories
          .where((c) => c.name.trim().toLowerCase() == residualPhrase)
          .firstOrNull;
      if (exactCat != null) {
        matchedCategoryName = exactCat.name;
        residualTokens.clear();
      } else {
        final exactWallet = wallets
            .where((w) => w.name.trim().toLowerCase() == residualPhrase)
            .firstOrNull;
        if (exactWallet != null) {
          matchedWalletName = exactWallet.name;
          residualTokens.clear();
        } else if (residualPhrase.length >= 3) {
          final partialWallet = wallets
              .where((w) => w.name.trim().toLowerCase().contains(residualPhrase))
              .firstOrNull;
          if (partialWallet != null) {
            matchedWalletName = partialWallet.name;
            residualTokens.clear();
          } else {
            final partialCat = allCategories
                .where(
                    (c) => c.name.trim().toLowerCase().contains(residualPhrase))
                .firstOrNull;
            if (partialCat != null) {
              matchedCategoryName = partialCat.name;
              residualTokens.clear();
            } else {
              matchedSearchQuery = residualPhrase;
            }
          }
        } else {
          matchedSearchQuery = residualPhrase;
        }
      }
    }

    final bool isComplete = residualTokens.isEmpty &&
        (hasExplicitTimeframe ||
            isIncome != null ||
            aggregation == AiAggregationType.topCategories ||
            matchedCategoryName != null ||
            matchedWalletName != null);

    return _LocalParseResult(
      isComplete: isComplete,
      filter: AiQueryParsedFilter(
        startDate: startDate,
        endDate: endDate,
        categoryName: matchedCategoryName,
        walletName: matchedWalletName,
        searchQuery: matchedSearchQuery,
        isIncome: isIncome,
        aggregation: aggregation,
        sortBy: sortBy,
      ),
    );
  }

  int? _monthNameToNumber(String raw) {
    final lower = raw.toLowerCase();
    if (lower.startsWith('jan')) return 1;
    if (lower.startsWith('feb')) return 2;
    if (lower.startsWith('mar')) return 3;
    if (lower.startsWith('apr')) return 4;
    if (lower == 'may') return 5;
    if (lower.startsWith('jun')) return 6;
    if (lower.startsWith('jul')) return 7;
    if (lower.startsWith('aug')) return 8;
    if (lower.startsWith('sep')) return 9;
    if (lower.startsWith('oct')) return 10;
    if (lower.startsWith('nov')) return 11;
    if (lower.startsWith('dec')) return 12;
    return null;
  }

  AiQueryParsedFilter _mergeFilters(
    AiQueryParsedFilter aiFilter,
    AiQueryParsedFilter localFilter,
  ) {
    return AiQueryParsedFilter(
      intentDescription: aiFilter.intentDescription,
      startDate: aiFilter.startDate ?? localFilter.startDate,
      endDate: aiFilter.endDate ?? localFilter.endDate,
      categoryName: aiFilter.categoryName ?? localFilter.categoryName,
      walletName: aiFilter.walletName ?? localFilter.walletName,
      searchQuery: aiFilter.searchQuery ??
          (aiFilter.categoryName == null && aiFilter.walletName == null
              ? localFilter.searchQuery
              : null),
      isIncome: aiFilter.isIncome ?? localFilter.isIncome,
      minAmount: aiFilter.minAmount ?? localFilter.minAmount,
      maxAmount: aiFilter.maxAmount ?? localFilter.maxAmount,
      aggregation: aiFilter.aggregation != AiAggregationType.sum
          ? aiFilter.aggregation
          : localFilter.aggregation,
      sortBy: aiFilter.sortBy != AiSortBy.dateDesc
          ? aiFilter.sortBy
          : localFilter.sortBy,
    );
  }

  Future<List<TransactionCategory>> _loadAllCategories() async {
    try {
      return await database.getAllCategories();
    } catch (_) {
      return [];
    }
  }

  Future<List<TransactionWallet>> _loadAllWallets() async {
    try {
      return await database.getAllWallets();
    } catch (_) {
      return [];
    }
  }

  Future<AiQueryParsedFilter> _extractQueryIntent({
    required String query,
    required DateTime now,
    required List<String> categoryNames,
    required List<String> walletNames,
  }) async {
    final walletsLine = walletNames.isNotEmpty
        ? "User accounts/wallets: ${jsonEncode(walletNames)}\n"
        : "";

    final systemPrompt = """
You are a financial query planner for the Xpenzi expense tracker.
Current local time: "${now.toIso8601String()}" (Year: ${now.year}, Month: ${now.month}, Day: ${now.day}).
User categories: ${jsonEncode(categoryNames)}
${walletsLine}Rules:
- Use exact calendar boundaries in local time: start of month is YYYY-MM-01T00:00:00; end of a past month is last day at 23:59:59; weeks run Monday 00:00:00 to Sunday 23:59:59.
- Convert the question into a single JSON object with keys:
  "startDate": ISO-8601 string (inclusive) or null for all-time.
  "endDate": ISO-8601 string (inclusive) or null for all-time.
  "category": Exact category name from User categories if matched, else null.
  "wallet": Exact wallet name from User accounts/wallets if matched, else null.
  "searchQuery": Specific merchant/title keyword (e.g. "Starbucks", "Uber") if applicable, else null. Never put generic words like "spent", "money", "transactions", "over", "under".
  "isIncome": true for income/earnings/salary, false for spending/expenses, null for both.
  "minAmount": Positive number if user specifies minimum/over/above/more than an amount, else null.
  "maxAmount": Positive number if user specifies maximum/under/below/less than an amount, else null.
  "aggregation": One of "sum", "max", "min", "avg", "count", "top_categories".
  "sortBy": One of "date_desc", "amount_desc", "amount_asc".

Examples:
Q: "Expenses over 500 on ICICI last month"
A: {"startDate":"2026-10-01T00:00:00","endDate":"2026-10-31T23:59:59","category":null,"wallet":"ICICI","searchQuery":null,"isIncome":false,"minAmount":500,"maxAmount":null,"aggregation":"sum","sortBy":"amount_desc"}
Q: "Where did my money go this month?"
A: {"startDate":"2026-11-01T00:00:00","endDate":"2026-11-21T23:59:59","category":null,"wallet":null,"searchQuery":null,"isIncome":false,"minAmount":null,"maxAmount":null,"aggregation":"top_categories","sortBy":"amount_desc"}

Return ONLY valid JSON with no extra text.
""";

    try {
      final aiJsonString = await aiManager.generateAnswer(
        prompt: query,
        systemInstruction: systemPrompt,
      );

      if (aiJsonString != null && aiJsonString.isNotEmpty) {
        final cleaned = _extractJsonObject(aiJsonString);
        if (cleaned != null) {
          final map = jsonDecode(cleaned);
          if (map is Map<String, dynamic>) {
            return AiQueryParsedFilter.fromMap(map);
          } else if (map is Map) {
            return AiQueryParsedFilter.fromMap(Map<String, dynamic>.from(map));
          }
        }
      }
    } catch (e) {
      debugPrint("Error parsing AI query intent: $e");
    }

    return const AiQueryParsedFilter();
  }

  TransactionCategory? _resolveCategory({
    required String? categoryName,
    required List<TransactionCategory> allCategories,
  }) {
    if (categoryName == null) return null;
    final target = categoryName.trim().toLowerCase();
    return allCategories
            .where((c) => c.name.trim().toLowerCase() == target)
            .firstOrNull ??
        allCategories
            .where((c) => c.name.trim().toLowerCase().contains(target))
            .firstOrNull;
  }

  String? _resolveWalletPk({
    required String? walletName,
    required List<TransactionWallet> wallets,
  }) {
    if (walletName == null) return null;
    final target = walletName.trim().toLowerCase();
    final wallet = wallets
            .where((w) => w.name.trim().toLowerCase() == target)
            .firstOrNull ??
        wallets
            .where((w) => w.name.trim().toLowerCase().contains(target))
            .firstOrNull;
    return wallet?.walletPk;
  }

  DateTimeRange? _resolveDateRange({
    required DateTime? startDate,
    required DateTime? endDate,
    required DateTime now,
  }) {
    if (startDate == null && endDate == null) return null;
    final start = startDate ?? DateTime(now.year - 1, 1, 1);
    final end = endDate ?? now;
    return DateTimeRange(
      start: start.isBefore(end) ? start : end,
      end: end.isAfter(start) ? end : start,
    );
  }

  Future<List<TransactionWithCategory>> _fetchMatchingTransactions(
    SearchFilters searchFilters, {
    bool includeBalanceCorrections = false,
  }) async {
    try {
      return await database
          .getAllTransactionsWithCategoryWalletBudgetObjectiveSubCategory(
        (tbl) {
          Expression<bool> base = database.onlyShowIfFollowsSearchFilters(
            tbl,
            searchFilters,
            joinedWithSubcategoriesTable: null,
            joinedWithCategories: false,
            joinedWithBudgets: false,
            joinedWithObjectives: false,
            joinedWithObjectiveLoans: null,
          );
          base = base & tbl.paid.equals(true);
          if (!includeBalanceCorrections) {
            base = base & tbl.categoryFk.equals("0").not();
          }
          return base;
        },
      );
    } catch (e) {
      debugPrint("Error querying matching transactions: $e");
      return [];
    }
  }

  String _formatMoney(AllWallets? allWallets, double amount) {
    return allWallets != null
        ? convertToMoney(allWallets, amount)
        : amount.toStringAsFixed(2);
  }

  String _formatLocalAnswer({
    required AiQueryParsedFilter parsedFilter,
    required String formattedAmount,
    required List<TransactionWithCategory> transactions,
    required DateTimeRange? dateRange,
    required AllWallets? allWallets,
    required double Function(Transaction) normalizedAmount,
  }) {
    final count = transactions.length;
    final scope = _formatScopeSuffix(parsedFilter, dateRange, allWallets);
    if (count == 0) {
      return "No matching transactions found$scope.";
    }

    final txWord = count == 1 ? "transaction" : "transactions";

    switch (parsedFilter.aggregation) {
      case AiAggregationType.max:
        final top = transactions.first;
        final title = top.transaction.name.trim().isNotEmpty
            ? top.transaction.name
            : top.category.name;
        return "Your biggest ${parsedFilter.isIncome == true ? 'income' : 'expense'}$scope was $title for $formattedAmount.";
      case AiAggregationType.min:
        final bottom = transactions.first;
        final title = bottom.transaction.name.trim().isNotEmpty
            ? bottom.transaction.name
            : bottom.category.name;
        return "Your smallest ${parsedFilter.isIncome == true ? 'income' : 'expense'}$scope was $title for $formattedAmount.";
      case AiAggregationType.avg:
        final label = parsedFilter.isIncome == true
            ? 'income'
            : parsedFilter.isIncome == false
                ? 'spending'
                : 'transaction amount';
        return "Your average $label$scope is $formattedAmount across $count $txWord.";
      case AiAggregationType.count:
        return "You had $count matching $txWord$scope totaling $formattedAmount.";
      case AiAggregationType.topCategories:
        final Map<String, double> totalsByCategory = {};
        for (final item in transactions) {
          final catName = item.subCategory?.name ?? item.category.name;
          totalsByCategory[catName] =
              (totalsByCategory[catName] ?? 0.0) +
                  normalizedAmount(item.transaction);
        }
        final sortedEntries = totalsByCategory.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        final topThree = sortedEntries
            .take(3)
            .map((e) => "${e.key} (${_formatMoney(allWallets, e.value)})")
            .join(", ");
        final kindLabel =
            parsedFilter.isIncome == true ? "income sources" : "spending";
        return "Top $kindLabel$scope: $topThree across $count $txWord.";
      case AiAggregationType.sum:
        if (parsedFilter.isIncome == true) {
          return "You earned a total of $formattedAmount across $count $txWord$scope.";
        } else if (parsedFilter.isIncome == false) {
          return "You spent a total of $formattedAmount across $count $txWord$scope.";
        } else {
          double spentTotal = 0.0;
          double earnedTotal = 0.0;
          for (final item in transactions) {
            final amt = normalizedAmount(item.transaction);
            if (item.transaction.income) {
              earnedTotal += amt;
            } else {
              spentTotal += amt;
            }
          }
          if (spentTotal > 0 && earnedTotal > 0) {
            return "You had $count $txWord$scope: ${_formatMoney(allWallets, spentTotal)} spent and ${_formatMoney(allWallets, earnedTotal)} earned.";
          } else if (earnedTotal > 0) {
            return "You earned a total of ${_formatMoney(allWallets, earnedTotal)} across $count $txWord$scope.";
          } else {
            return "You spent a total of ${_formatMoney(allWallets, spentTotal)} across $count $txWord$scope.";
          }
        }
    }
  }

  String _formatScopeSuffix(
    AiQueryParsedFilter filter,
    DateTimeRange? dateRange,
    AllWallets? allWallets,
  ) {
    final parts = <String>[];
    if (filter.categoryName != null) {
      parts.add("in ${filter.categoryName}");
    }
    if (filter.walletName != null) {
      parts.add("on ${filter.walletName}");
    }
    if (filter.searchQuery != null) {
      parts.add("for \"${filter.searchQuery}\"");
    }
    if (filter.minAmount != null) {
      parts.add("over ${_formatMoney(allWallets, filter.minAmount!)}");
    }
    if (filter.maxAmount != null) {
      parts.add("under ${_formatMoney(allWallets, filter.maxAmount!)}");
    }
    if (dateRange != null) {
      final fmt = DateFormat('MMM d');
      final sameDay = dateRange.start.year == dateRange.end.year &&
          dateRange.start.month == dateRange.end.month &&
          dateRange.start.day == dateRange.end.day;
      if (sameDay) {
        parts.add("on ${fmt.format(dateRange.start)}");
      } else {
        parts.add(
            "from ${fmt.format(dateRange.start)} to ${fmt.format(dateRange.end)}");
      }
    }
    return parts.isEmpty ? "" : " ${parts.join(' ')}";
  }

  String? _extractJsonObject(String raw) {
    final match = RegExp(r'\{[\s\S]*\}').firstMatch(raw);
    return match?.group(0);
  }
}

class _LocalParseResult {
  final bool isComplete;
  final AiQueryParsedFilter filter;

  const _LocalParseResult({
    required this.isComplete,
    required this.filter,
  });
}
