import 'package:budget/database/tables.dart';
import 'package:budget/struct/localNlpParser.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime now = DateTime(2026, 11, 28, 12, 0, 0);

  late List<TransactionCategory> testCategories;
  late List<TransactionWallet> testWallets;

  setUp(() {
    appStateSettings = <String, dynamic>{
      'selectedWalletPk': 'icici',
    };

    testCategories = [
      TransactionCategory(
        categoryPk: 'food',
        name: 'Food & Dining',
        dateCreated: now,
        order: 0,
        income: false,
        archived: false,
      ),
      TransactionCategory(
        categoryPk: 'transport',
        name: 'Transport',
        dateCreated: now,
        order: 1,
        income: false,
        archived: false,
      ),
      TransactionCategory(
        categoryPk: 'groceries',
        name: 'Groceries',
        dateCreated: now,
        order: 2,
        income: false,
        archived: false,
      ),
      TransactionCategory(
        categoryPk: 'entertainment',
        name: 'Entertainment',
        dateCreated: now,
        order: 3,
        income: false,
        archived: false,
      ),
      TransactionCategory(
        categoryPk: 'health',
        name: 'Health',
        dateCreated: now,
        order: 4,
        income: false,
        archived: false,
      ),
      TransactionCategory(
        categoryPk: 'utilities',
        name: 'Bills & Utilities',
        dateCreated: now,
        order: 5,
        income: false,
        archived: false,
      ),
    ];

    testWallets = [
      TransactionWallet(
        walletPk: 'icici',
        name: 'ICICI Bank XX322',
        dateCreated: now,
        order: 0,
        decimals: 2,
        archived: false,
      ),
      TransactionWallet(
        walletPk: 'hdfc',
        name: 'HDFC Credit Card 4321',
        dateCreated: now,
        order: 1,
        decimals: 2,
        archived: false,
      ),
      TransactionWallet(
        walletPk: 'pluxee',
        name: 'Pluxee Meal Card',
        dateCreated: now,
        order: 2,
        decimals: 2,
        archived: false,
      ),
      TransactionWallet(
        walletPk: 'cash',
        name: 'Cash',
        dateCreated: now,
        order: 3,
        decimals: 2,
        archived: false,
      ),
    ];
  });

  group('Notification spam, reminder, OTP, and chat filters', () {
    test('detects payment reminders and scheduled pre-debits', () {
      expect(
        isPaymentReminderOrPendingNotice(
          'Your credit card bill of Rs 4,500 is due on 30-Nov',
        ),
        isTrue,
      );
      expect(
        isPaymentReminderOrPendingNotice(
          'AutoPay of Rs 499 will be debited on 01-Dec',
        ),
        isTrue,
      );
      expect(
        isPaymentReminderOrPendingNotice(
          'Rs 499 has been debited for Netflix subscription',
        ),
        isFalse,
      );
    });

    test('detects promotional and loyalty point messages', () {
      expect(
        isPromotionalOrMarketingNotification(
          'Earn ₹1,000 welcome rewards with Flex today',
        ),
        isTrue,
      );
      expect(
        isPromotionalOrMarketingNotification(
          'Your myG Loyalty account 86065537 reward points credited: 150 pts',
        ),
        isTrue,
      );
      expect(
        isPromotionalOrMarketingNotification(
          'Your A/c XX322 has been debited for Rs 250.00 at Starbucks',
        ),
        isFalse,
      );
    });

    test('detects chat and media notifications', () {
      expect(isChatOrMediaNotification('📷 Sent 2 photos'), isTrue);
      expect(isChatOrMediaNotification('Missed voice call'), isTrue);
      expect(
        isChatOrMediaNotification(
          'Acct XX322 debited for Rs 330.00 on 17-Nov-26; LOKESH S credited',
        ),
        isFalse,
      );
    });

    test('filters non-financial packages unless explicitly whitelisted', () {
      expect(isNonFinancialPackageByDefault('com.whatsapp'), isTrue);
      expect(isNonFinancialPackageByDefault('com.navlinlabs.xpenzi'), isTrue);
      expect(
        isNonFinancialPackageByDefault(
          'com.whatsapp',
          allowedPackagesString: 'whatsapp',
        ),
        isFalse,
      );
      expect(
        isNonFinancialPackageByDefault('com.google.android.apps.nbu.paisa.user'),
        isFalse,
      );
    });

    test('rejects OTP verification codes', () {
      expect(
        hasConfirmedFinancialTransactionContext(
          '123456 is your OTP for Rs 500 transaction. Do not share this OTP.',
        ),
        isFalse,
      );
    });
  });

  group('parseTransactionFromNotificationText', () {
    test('parses dual debit/credit bank SMS and ignores available balance', () async {
      final parsed = await parseTransactionFromNotificationText(
        'Acct XX322 debited for Rs 330.00 on 17-Nov-26; LOKESH S credited. Avl bal Rs.2474.15',
        null,
        cachedCategories: testCategories,
        cachedWallets: testWallets,
        fallbackSelectedWalletPk: 'cash',
      );

      expect(parsed, isNotNull);
      expect(parsed!.amount, 330.0);
      expect(parsed.income, isFalse);
      expect(parsed.wallet?.walletPk, 'icici');
      expect(parsed.title.toLowerCase(), contains('lokesh'));
    });

    test('parses salary/incoming credit SMS as income', () async {
      final parsed = await parseTransactionFromNotificationText(
        'Your a/c XX322 is credited with INR 50,000.00 from ACME CORP. Avl bal INR 85,000.00',
        null,
        cachedCategories: testCategories,
        cachedWallets: testWallets,
      );

      expect(parsed, isNotNull);
      expect(parsed!.amount, 50000.0);
      expect(parsed.income, isTrue);
      expect(parsed.wallet?.walletPk, 'icici');
    });

    test('matches merchant category and card ending wallet', () async {
      final parsed = await parseTransactionFromNotificationText(
        'Rs 450.00 spent on card ending 4321 at Swiggy',
        null,
        cachedCategories: testCategories,
        cachedWallets: testWallets,
      );

      expect(parsed, isNotNull);
      expect(parsed!.amount, 450.0);
      expect(parsed.income, isFalse);
      expect(parsed.category?.name, 'Food & Dining');
      expect(parsed.wallet?.walletPk, 'hdfc');
    });

    test('detects meal card wallet and food category', () async {
      final parsed = await parseTransactionFromNotificationText(
        'INR 180 debited from Pluxee Meal Card at Cafe Coffee Day',
        null,
        cachedCategories: testCategories,
        cachedWallets: testWallets,
      );

      expect(parsed, isNotNull);
      expect(parsed!.amount, 180.0);
      expect(parsed.income, isFalse);
      expect(parsed.category?.name, 'Food & Dining');
      expect(parsed.wallet?.walletPk, 'pluxee');
    });

    test('parses European comma-decimal format and transport category', () async {
      final parsed = await parseTransactionFromNotificationText(
        '45,99 € debited from your account at Uber',
        null,
        cachedCategories: testCategories,
        cachedWallets: testWallets,
      );

      expect(parsed, isNotNull);
      expect(parsed!.amount, 45.99);
      expect(parsed.income, isFalse);
      expect(parsed.category?.name, 'Transport');
    });

    test('returns null for promotional offers and due-date reminders', () async {
      final promo = await parseTransactionFromNotificationText(
        'Earn ₹1,000 welcome rewards with Flex',
        null,
        cachedCategories: testCategories,
        cachedWallets: testWallets,
      );
      final reminder = await parseTransactionFromNotificationText(
        'Reminder: Electricity bill of Rs 1,200 will be debited on 05-Dec',
        null,
        cachedCategories: testCategories,
        cachedWallets: testWallets,
      );

      expect(promo, isNull);
      expect(reminder, isNull);
    });
  });
}
