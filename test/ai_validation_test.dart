import 'package:budget/struct/ai/aiManager.dart';
import 'package:budget/struct/ai/aiProvider.dart';
import 'package:budget/struct/ai/askAiQueryEngine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const Map<String, List<String>> sampleCatalog = {
    'Food & Dining': ['Coffee', 'Restaurants'],
    'Transport': ['Fuel', 'Rideshare'],
    'Groceries': [],
  };

  const List<String> sampleWallets = ['ICICI Bank', 'HDFC Credit Card', 'Cash'];

  group('AiManager anti-hallucination validation', () {
    test('normalizes casing to exact catalog category and subcategory', () {
      final result = aiManager.validateCategoryPairForTest(
        'food & dining',
        'coffee',
        sampleCatalog,
      );
      expect(result['category'], 'Food & Dining');
      expect(result['subcategory'], 'Coffee');
    });

    test('drops hallucinated categories and literal null-like strings', () {
      final hallucinated = aiManager.validateCategoryPairForTest(
        'Luxury Yacht Dining',
        'Yacht Coffee',
        sampleCatalog,
      );
      expect(hallucinated['category'], isNull);
      expect(hallucinated['subcategory'], isNull);

      for (final nullLike in ['null', 'None', 'n/a', 'UNKNOWN', '   ', '']) {
        final res = aiManager.validateCategoryPairForTest(
          nullLike,
          nullLike,
          sampleCatalog,
        );
        expect(res['category'], isNull);
        expect(res['subcategory'], isNull);
      }
    });

    test('resolves subcategory misplaced in category field to its parent', () {
      final result = aiManager.validateCategoryPairForTest(
        'Coffee',
        null,
        sampleCatalog,
      );
      expect(result['category'], 'Food & Dining');
      expect(result['subcategory'], 'Coffee');
    });

    test('drops mismatched subcategory while keeping valid parent category', () {
      final result = aiManager.validateCategoryPairForTest(
        'Transport',
        'Coffee',
        sampleCatalog,
      );
      expect(result['category'], 'Transport');
      expect(result['subcategory'], isNull);
    });

    test('validates wallet names and drops unknown wallets', () {
      expect(
        aiManager.validateWalletNameForTest('icici bank', sampleWallets),
        'ICICI Bank',
      );
      expect(
        aiManager.validateWalletNameForTest('Imaginary Wallet', sampleWallets),
        isNull,
      );
      expect(aiManager.validateWalletNameForTest('null', sampleWallets), isNull);
    });

    test('sanitizes ParsedAiTransaction amounts and hallucinated fields', () {
      final sanitized = aiManager.validateTransactionsForTest(
        [
          ParsedAiTransaction(
            title: 'Starbucks',
            amount: 350.0,
            income: false,
            categoryName: 'food & dining',
            subCategoryName: 'coffee',
            walletName: 'hdfc credit card',
            note: 'null',
          ),
          ParsedAiTransaction(
            title: 'Invalid NaN',
            amount: double.nan,
            income: false,
            categoryName: 'Made Up Category',
            walletName: 'Made Up Bank',
            note: 'N/A',
          ),
          ParsedAiTransaction(
            title: 'Negative Amt',
            amount: -10.0,
            income: false,
          ),
        ],
        sampleCatalog,
        sampleWallets,
      );

      expect(sanitized, hasLength(3));

      expect(sanitized![0].title, 'Starbucks');
      expect(sanitized[0].amount, 350.0);
      expect(sanitized[0].categoryName, 'Food & Dining');
      expect(sanitized[0].subCategoryName, 'Coffee');
      expect(sanitized[0].walletName, 'HDFC Credit Card');
      expect(sanitized[0].note, isNull);

      expect(sanitized[1].amount, isNull);
      expect(sanitized[1].categoryName, isNull);
      expect(sanitized[1].walletName, isNull);
      expect(sanitized[1].note, isNull);

      expect(sanitized[2].amount, isNull);
    });
  });

  group('AiQueryParsedFilter.fromMap', () {
    test('parses aggregations, dates, amounts, and null strings accurately', () {
      final biggest = AiQueryParsedFilter.fromMap({
        'startDate': '2026-11-01T00:00:00',
        'endDate': '2026-11-30T23:59:59',
        'category': 'Groceries',
        'wallet': 'null',
        'searchQuery': '',
        'isIncome': false,
        'minAmount': '500',
        'maxAmount': 2500,
        'aggregation': 'biggest',
      });

      expect(biggest.startDate, DateTime(2026, 11, 1, 0, 0, 0));
      expect(biggest.endDate, DateTime(2026, 11, 30, 23, 59, 59));
      expect(biggest.categoryName, 'Groceries');
      expect(biggest.walletName, isNull);
      expect(biggest.searchQuery, isNull);
      expect(biggest.isIncome, isFalse);
      expect(biggest.minAmount, 500.0);
      expect(biggest.maxAmount, 2500.0);
      expect(biggest.aggregation, AiAggregationType.max);
      expect(biggest.sortBy, AiSortBy.amountDesc);
      expect(biggest.hasAnyFilter, isTrue);

      final breakdown = AiQueryParsedFilter.fromMap({
        'aggregation': 'top_categories',
      });
      expect(breakdown.aggregation, AiAggregationType.topCategories);
      expect(breakdown.sortBy, AiSortBy.amountDesc);
      expect(breakdown.hasAnyFilter, isTrue);
    });
  });
}
