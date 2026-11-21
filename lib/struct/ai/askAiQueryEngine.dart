import 'dart:convert';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/transactionFilters.dart';
import 'package:budget/struct/ai/aiManager.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

enum AiAggregationType {
  sum,
  max,
  min,
  avg,
  count,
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
  final String? searchQuery;
  final bool? isIncome;
  final AiAggregationType aggregation;
  final AiSortBy sortBy;

  const AiQueryParsedFilter({
    this.intentDescription,
    this.startDate,
    this.endDate,
    this.categoryName,
    this.searchQuery,
    this.isIncome,
    this.aggregation = AiAggregationType.sum,
    this.sortBy = AiSortBy.dateDesc,
  });

  bool get hasAnyFilter =>
      startDate != null ||
      endDate != null ||
      (categoryName != null && categoryName!.trim().isNotEmpty) ||
      (searchQuery != null && searchQuery!.trim().isNotEmpty) ||
      isIncome != null;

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
      _ => AiAggregationType.sum,
    };

    final sortRaw = map["sortBy"]?.toString().toLowerCase().trim();
    final sortBy = switch (sortRaw) {
      "amount_desc" => AiSortBy.amountDesc,
      "amount_asc" => AiSortBy.amountAsc,
      _ => aggregation == AiAggregationType.max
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
      searchQuery: _nullIfEmpty(map["searchQuery"]?.toString()),
      isIncome: map["isIncome"] is bool ? map["isIncome"] as bool : null,
      aggregation: aggregation,
      sortBy: sortBy,
    );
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

    // 1. Fetch live categories for semantic matching
    final allCategories = await _loadAllCategories();
    final categoryNames = allCategories.map((c) => c.name).toSet().toList();

    // 2. Try fast deterministic local parse first
    final localHint = _tryLocalParse(query, now, allCategories);

    AiQueryParsedFilter parsedFilter;
    if (localHint.isComplete) {
      parsedFilter = localHint.filter;
    } else {
      // 3. Single LLM call to extract structured query plan
      final aiFilter = await _extractQueryIntent(
        query: query,
        now: now,
        categoryNames: categoryNames,
      );

      // Merge LLM output with local hints so date/polarity/aggregation never drop
      parsedFilter = _mergeFilters(aiFilter, localHint.filter);

      if (!parsedFilter.hasAnyFilter) {
        throw Exception(
          "Could not understand that query. Try including a timeframe, category, or keyword (e.g. \"spent this month\" or \"groceries last week\").",
        );
      }
    }

    // 4. Resolve matched Category FK
    final matchedCategoryPk = _resolveCategoryPk(
      categoryName: parsedFilter.categoryName,
      allCategories: allCategories,
    );

    // 5. Construct SearchFilters for local SQLite query
    final dateRange = _resolveDateRange(
      startDate: parsedFilter.startDate,
      endDate: parsedFilter.endDate,
      now: now,
    );

    final searchFilters = SearchFilters(
      dateTimeRange: dateRange,
      categoryPks: matchedCategoryPk != null ? [matchedCategoryPk] : [],
      searchQuery: parsedFilter.searchQuery,
      paidStatus: [PaidStatus.paid],
      expenseIncome: parsedFilter.isIncome == true
          ? [ExpenseIncome.income]
          : parsedFilter.isIncome == false
              ? [ExpenseIncome.expense]
              : [],
    );

    // 6. Query Drift SQLite locally
    final matchingTransactions = await _fetchMatchingTransactions(searchFilters);

    AllWallets? allWallets;
    try {
      allWallets = Provider.of<AllWallets>(context, listen: false);
    } catch (_) {}

    // Helper to convert transaction amount to primary currency
    double normalizedAmount(Transaction tx) {
      final ratio = allWallets != null
          ? amountRatioToPrimaryCurrencyGivenPk(allWallets, tx.walletFk)
          : 1.0;
      return tx.amount.abs() * ratio;
    }

    // 7. Sort transactions if requested (e.g. biggest/smallest expense)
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
        case AiAggregationType.count:
          for (final item in matchingTransactions) {
            metricAmount += normalizedAmount(item.transaction);
          }
          break;
      }
    }

    final formattedMetric = allWallets != null
        ? convertToMoney(allWallets, metricAmount)
        : metricAmount.toStringAsFixed(2);

    // 9. Format exact, instant answer locally (no 2nd LLM round-trip)
    final answer = _formatLocalAnswer(
      parsedFilter: parsedFilter,
      formattedAmount: formattedMetric,
      transactions: matchingTransactions,
      dateRange: dateRange,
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
    if (tokens.any((t) => const {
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

    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);

    if (lower.contains('today')) {
      startDate = todayStart;
      endDate = todayEnd;
      matchedDatePhrase = 'today';
    } else if (lower.contains('yesterday')) {
      final y = todayStart.subtract(const Duration(days: 1));
      startDate = y;
      endDate = DateTime(y.year, y.month, y.day, 23, 59, 59);
      matchedDatePhrase = 'yesterday';
    } else if (lower.contains('this week')) {
      final monday = todayStart.subtract(Duration(days: now.weekday - 1));
      startDate = monday;
      endDate = todayEnd;
      matchedDatePhrase = 'this week';
    } else if (lower.contains('last week')) {
      final thisMonday = todayStart.subtract(Duration(days: now.weekday - 1));
      final lastMonday = thisMonday.subtract(const Duration(days: 7));
      final lastSunday = thisMonday.subtract(const Duration(seconds: 1));
      startDate = lastMonday;
      endDate = lastSunday;
      matchedDatePhrase = 'last week';
    } else if (lower.contains('this month')) {
      startDate = DateTime(now.year, now.month, 1);
      endDate = todayEnd;
      matchedDatePhrase = 'this month';
    } else if (lower.contains('last month')) {
      final firstOfThisMonth = DateTime(now.year, now.month, 1);
      final lastOfPrevMonth =
          firstOfThisMonth.subtract(const Duration(seconds: 1));
      startDate = DateTime(lastOfPrevMonth.year, lastOfPrevMonth.month, 1);
      endDate = lastOfPrevMonth;
      matchedDatePhrase = 'last month';
    } else if (lower.contains('this year')) {
      startDate = DateTime(now.year, 1, 1);
      endDate = todayEnd;
      matchedDatePhrase = 'this year';
    } else if (lower.contains('last year')) {
      startDate = DateTime(now.year - 1, 1, 1);
      endDate = DateTime(now.year - 1, 12, 31, 23, 59, 59);
      matchedDatePhrase = 'last year';
    } else {
      final lastNDaysMatch = RegExp(r'last\s+(\d+)\s+days?').firstMatch(lower);
      if (lastNDaysMatch != null) {
        final days = int.tryParse(lastNDaysMatch.group(1) ?? '');
        if (days != null && days > 0 && days <= 3650) {
          startDate = todayStart.subtract(Duration(days: days - 1));
          endDate = todayEnd;
          matchedDatePhrase = lastNDaysMatch.group(0);
        }
      }
    }

    // Check if remaining words are just filler (no category/merchant keyword)
    String remaining = lower;
    if (matchedDatePhrase != null) {
      remaining = remaining.replaceAll(matchedDatePhrase, ' ');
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
      'total',
      'all',
      'show',
      'get',
      'what',
      'whats',
      'what\'s',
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
      ...expenseWords,
      ...incomeWords,
    };
    final residualTokens = remaining
        .replaceAll(RegExp(r'[^\w\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty && !fillerWords.contains(t))
        .toList();

    // If there is a single residual token and it matches an exact category name, resolve it locally too!
    String? matchedCategoryName;
    if (residualTokens.length == 1) {
      final token = residualTokens.first;
      final exactCat = allCategories
          .where((c) => c.name.toLowerCase() == token)
          .firstOrNull;
      if (exactCat != null) {
        matchedCategoryName = exactCat.name;
        residualTokens.clear();
      }
    }

    final bool isComplete =
        residualTokens.isEmpty && (startDate != null || isIncome != null);

    return _LocalParseResult(
      isComplete: isComplete,
      filter: AiQueryParsedFilter(
        startDate: startDate,
        endDate: endDate,
        categoryName: matchedCategoryName,
        isIncome: isIncome,
        aggregation: aggregation,
        sortBy: sortBy,
      ),
    );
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
      searchQuery: aiFilter.searchQuery,
      isIncome: aiFilter.isIncome ?? localFilter.isIncome,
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

  Future<AiQueryParsedFilter> _extractQueryIntent({
    required String query,
    required DateTime now,
    required List<String> categoryNames,
  }) async {
    final systemPrompt = """
You are a financial query planner for the Xpenzi expense tracker.
Current local time: "${now.toIso8601String()}" (Year: ${now.year}, Month: ${now.month}, Day: ${now.day}).
User categories: ${jsonEncode(categoryNames)}

Convert the user's question into a structured JSON query plan:
- "startDate": ISO-8601 string (inclusive start) or null for all-time.
- "endDate": ISO-8601 string (inclusive end) or null for all-time.
- "category": Exact category name from User categories if applicable, else null.
- "searchQuery": Specific merchant/title keyword (e.g. "Starbucks", "Uber") if applicable, else null. Do NOT put generic words like "spent", "money", "transactions" here.
- "isIncome": true for income/earnings/salary, false for spending/expenses, null for both.
- "aggregation": One of "sum", "max", "min", "avg", "count".
- "sortBy": One of "date_desc", "amount_desc", "amount_asc".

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

  String? _resolveCategoryPk({
    required String? categoryName,
    required List<TransactionCategory> allCategories,
  }) {
    if (categoryName == null) return null;
    final target = categoryName.trim().toLowerCase();
    final cat = allCategories
            .where((c) => c.name.toLowerCase() == target)
            .firstOrNull ??
        allCategories
            .where((c) => c.name.toLowerCase().contains(target))
            .firstOrNull;
    return cat?.categoryPk;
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
    SearchFilters searchFilters,
  ) async {
    try {
      return await database
          .getAllTransactionsWithCategoryWalletBudgetObjectiveSubCategory(
        (tbl) {
          return database.onlyShowIfFollowsSearchFilters(
            tbl,
            searchFilters,
            joinedWithSubcategoriesTable: null,
            joinedWithCategories: false,
            joinedWithBudgets: false,
            joinedWithObjectives: false,
            joinedWithObjectiveLoans: null,
          );
        },
      );
    } catch (e) {
      debugPrint("Error querying matching transactions: $e");
      return [];
    }
  }

  String _formatLocalAnswer({
    required AiQueryParsedFilter parsedFilter,
    required String formattedAmount,
    required List<TransactionWithCategory> transactions,
    required DateTimeRange? dateRange,
  }) {
    final count = transactions.length;
    if (count == 0) {
      return "No matching transactions found${_formatScopeSuffix(parsedFilter, dateRange)}.";
    }

    final scope = _formatScopeSuffix(parsedFilter, dateRange);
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
        return "Your average ${parsedFilter.isIncome == true ? 'income' : 'spending'}$scope is $formattedAmount across $count $txWord.";
      case AiAggregationType.count:
        return "You had $count matching $txWord$scope totaling $formattedAmount.";
      case AiAggregationType.sum:
        final verb = parsedFilter.isIncome == true ? "earned" : "spent";
        return "You $verb a total of $formattedAmount across $count $txWord$scope.";
    }
  }

  String _formatScopeSuffix(
    AiQueryParsedFilter filter,
    DateTimeRange? dateRange,
  ) {
    final parts = <String>[];
    if (filter.categoryName != null) {
      parts.add("in ${filter.categoryName}");
    }
    if (filter.searchQuery != null) {
      parts.add("for \"${filter.searchQuery}\"");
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
