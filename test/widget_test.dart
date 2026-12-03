import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_accounts_manager/app/app_router.dart';
import 'package:my_accounts_manager/app/app_theme.dart';
import 'package:my_accounts_manager/app/app_widgets.dart';
import 'package:my_accounts_manager/app/my_accounts_manager_app.dart';
import 'package:my_accounts_manager/app/privacy_state.dart';
import 'package:my_accounts_manager/core/database/app_database.dart';
import 'package:my_accounts_manager/core/database/database_provider.dart';
import 'package:my_accounts_manager/core/formatting/date_timestamp.dart';
import 'package:my_accounts_manager/core/time/today_provider.dart';
import 'package:my_accounts_manager/features/accounts/accounts_providers.dart';
import 'package:my_accounts_manager/features/accounts/data/accounts_repository.dart';
import 'package:my_accounts_manager/features/accounts/presentation/archived_accounts_page.dart';
import 'package:my_accounts_manager/features/backup/backup_providers.dart';
import 'package:my_accounts_manager/features/budgets/budget_providers.dart';
import 'package:my_accounts_manager/features/budgets/domain/budget.dart';
import 'package:my_accounts_manager/features/categories/categories_providers.dart';
import 'package:my_accounts_manager/features/my_khata/data/khata_repository.dart';
import 'package:my_accounts_manager/features/my_khata/khata_providers.dart';
import 'package:my_accounts_manager/features/notifications/data/notification_preferences.dart';
import 'package:my_accounts_manager/features/notifications/notifications_providers.dart';
import 'package:my_accounts_manager/features/reports/presentation/reports_page.dart';
import 'package:my_accounts_manager/features/reports/presentation/simple_report_transactions_sheet.dart';
import 'package:my_accounts_manager/features/reports/presentation/simple_reports_page.dart';
import 'package:my_accounts_manager/features/reports/reports_view_mode.dart';
import 'package:my_accounts_manager/features/settings/data/settings_repository.dart';
import 'package:my_accounts_manager/features/settings/settings_providers.dart';
import 'package:my_accounts_manager/features/transactions/data/transactions_repository.dart';
import 'package:my_accounts_manager/features/transactions/presentation/add_transaction_page.dart';
import 'package:my_accounts_manager/features/transactions/presentation/history_page.dart';
import 'package:my_accounts_manager/features/transactions/presentation/transaction_list_tile.dart';
import 'package:my_accounts_manager/features/transactions/transactions_providers.dart';

late AppDatabase testDatabase;
late AccountRow testAccount;

TransactionHistoryItem _reportHistoryItem({
  required String id,
  required int date,
  required String accountId,
  required String category,
  required int amountPaise,
  String type = 'expense',
  String? note,
}) => TransactionHistoryItem(
  transaction: TransactionRow(
    id: id,
    accountId: accountId,
    categoryId: 'category-$category',
    type: type,
    amountPaise: amountPaise,
    transactionDate: date,
    createdAt: date,
    updatedAt: date,
    note: note,
  ),
  accountName: 'Widget test Account',
  categoryName: category,
);

void main() {
  setUp(() async {
    testDatabase = AppDatabase.forTesting(NativeDatabase.memory());
    final accountId = await AccountsRepository(
      testDatabase,
    ).createAccount(name: 'Widget test Account');
    testAccount = (await AccountsRepository(
      testDatabase,
    ).getAccount(accountId))!;
    appRouter.go('/');
  });

  Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder finder, {
    Duration interval = const Duration(milliseconds: 50),
    int maxPumps = 40,
  }) async {
    for (var attempt = 0; attempt < maxPumps; attempt++) {
      if (finder.evaluate().isNotEmpty) return;
      await tester.pump(interval);
    }

    throw TestFailure(
      'The expected widget did not appear within '
      '${interval * maxPumps}.',
    );
  }

  Future<void> pumpApp(
    WidgetTester tester, {
    bool liveHistory = false,
    List<TransactionHistoryItem>? historyItems,
    bool includeCategories = false,
    List<AccountRow>? accountRows,
    TransactionsRepository? repository,
    List<KhataPersonSummary> khataPeople = const [],
    bool amountsHidden = false,
    int? today,
  }) async {
    final categoryRows = includeCategories
        ? await tester.runAsync(
                () => testDatabase.select(testDatabase.categories).get(),
              ) ??
              <CategoryRow>[]
        : <CategoryRow>[];
    // Typical phone viewport (about 411 x 914 logical pixels).
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    addTearDown(() async {
      // Unmount consumers before closing the in-memory database.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await testDatabase.close();
    });

    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('app-screenshot-boundary'),
        child: ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(testDatabase),

            // These are navigation/form tests. Repository stream behavior is
            // covered separately, so use deterministic streams here and avoid
            // opening Drift query subscriptions from the widget tree.
            activeAccountsProvider.overrideWith(
              (ref) => Stream.value(accountRows ?? [testAccount]),
            ),
            themeModeProvider.overrideWith(
              (ref) => Stream.value(ThemeMode.light),
            ),
            lastBackupAtProvider.overrideWith((ref) => Stream.value(null)),
            storedAmountsHiddenProvider.overrideWith(
              (ref) => Stream.value(amountsHidden),
            ),
            storedReportsViewModeProvider.overrideWith(
              (ref) => Stream.value(null),
            ),
            if (today != null) todayProvider.overrideWithValue(today),
            budgetSettingsProvider.overrideWith(
              (ref) => Stream.value(const BudgetSettings()),
            ),
            khataPeopleSummariesProvider.overrideWith(
              (ref) => Stream.value(khataPeople),
            ),
            // The bell badge and More tile read these; keep Drift out of the tree.
            khataEntriesProvider.overrideWith(
              (ref, personId) => Stream.value(<KhataEntryItem>[]),
            ),
            notificationPreferencesProvider.overrideWith(
              (ref) => Stream.value(const NotificationPreferences()),
            ),
            allAccountsProvider.overrideWith(
              (ref) => Stream.value([testAccount]),
            ),
            totalActiveBalancePaiseProvider.overrideWith(
              (ref) => Stream.value(0),
            ),
            accountBalancePaiseProvider.overrideWith(
              (ref, accountId) => Stream.value(0),
            ),
            balanceAdjustmentsProvider.overrideWith(
              (ref, accountId) => Stream.value(<BalanceAdjustmentRow>[]),
            ),
            activeCategoriesByTypeProvider.overrideWith(
              (ref, type) => Stream.value(
                categoryRows
                    .where(
                      (category) => category.type == type && category.isActive,
                    )
                    .toList(),
              ),
            ),
            recentCategoriesByTypeProvider.overrideWith(
              (ref, type) => Stream.value(
                categoryRows
                    .where(
                      (category) => category.type == type && category.isActive,
                    )
                    .toList(),
              ),
            ),
            if (repository != null)
              transactionsRepositoryProvider.overrideWithValue(repository),
            transactionHistoryProvider.overrideWith((ref, filter) {
              if (historyItems != null) {
                return Stream.value(historyItems);
              }
              if (liveHistory) {
                return TransactionsRepository(testDatabase).watchHistory(
                  accountId: filter.accountId,
                  fromDate: filter.fromDate,
                  throughDate: filter.throughDate,
                  type: filter.type,
                );
              }
              return Stream.value(<TransactionHistoryItem>[]);
            }),
          ],
          child: const MyAccountsManagerApp(),
        ),
      ),
    );
    await pumpUntilFound(tester, find.text('Home'));
  }

  /// History moved off the bottom bar; Home's app bar opens it.
  Future<void> openHistory(WidgetTester tester) async {
    await tester.tap(find.byTooltip('History'));
    await pumpUntilFound(tester, find.widgetWithText(AppBar, 'History'));
    // Finish the route transition so Home is offstage. Not pumpAndSettle:
    // History's loading shimmer repeats.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('Home Recent transaction shows its category icon', (
    tester,
  ) async {
    await TransactionsRepository(testDatabase).createTransaction(
      accountId: testAccount.id,
      categoryId: '10000000-0000-4000-8000-000000000002',
      type: 'expense',
      amountPaise: 12500,
      transactionDate: DateTime.utc(
        DateTime.now().year,
        DateTime.now().month,
        DateTime.now().day,
      ).millisecondsSinceEpoch,
      note: 'Home category icon',
    );
    final historyItems =
        await tester.runAsync(
          () => TransactionsRepository(testDatabase).watchHistory().first,
        ) ??
        <TransactionHistoryItem>[];
    await pumpApp(tester, historyItems: historyItems);

    final categoryBadge = find.byType(CategoryIconBadge);
    await tester.scrollUntilVisible(
      categoryBadge,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await pumpUntilFound(tester, categoryBadge);
    expect(
      find.descendant(
        of: categoryBadge,
        matching: find.byIcon(Icons.shopping_basket_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: categoryBadge,
        matching: find.byIcon(Icons.north_east_rounded),
      ),
      findsNothing,
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Reports Top transactions shows its category icon', (
    tester,
  ) async {
    await TransactionsRepository(testDatabase).createTransaction(
      accountId: testAccount.id,
      categoryId: '10000000-0000-4000-8000-000000000002',
      type: 'expense',
      amountPaise: 12500,
      transactionDate: DateTime.utc(
        DateTime.now().year,
        DateTime.now().month,
        DateTime.now().day,
      ).millisecondsSinceEpoch,
      note: 'Reports category icon',
    );
    final historyItems =
        await tester.runAsync(
          () => TransactionsRepository(testDatabase).watchHistory().first,
        ) ??
        <TransactionHistoryItem>[];
    await pumpApp(tester, historyItems: historyItems);

    await tester.tap(find.text('Reports').last);
    // Reports is a lazy ListView: the Largest expenses section sits below the
    // fold and is not built until scrolled to. Wait for the page, then scroll.
    await pumpUntilFound(tester, find.byType(ReportsPage));
    await pumpUntilFound(
      tester,
      find.descendant(
        of: find.byType(ReportsPage),
        matching: find.byType(Scrollable),
      ),
    );

    final reportsScrollable = find
        .descendant(
          of: find.byType(ReportsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    final largestExpenseSubtitle = find.textContaining('Groceries ·');
    await tester.scrollUntilVisible(
      largestExpenseSubtitle,
      300,
      scrollable: reportsScrollable,
    );
    await pumpUntilFound(tester, largestExpenseSubtitle);

    expect(find.text('Largest expenses'), findsOneWidget);

    final largestExpenseRow = find.ancestor(
      of: largestExpenseSubtitle,
      matching: find.byType(ListTile),
    );
    final largestExpenseBadge = find.descendant(
      of: largestExpenseRow,
      matching: find.byType(CategoryIconBadge),
    );
    expect(largestExpenseBadge, findsOneWidget);
    expect(
      find.descendant(
        of: largestExpenseBadge,
        matching: find.byIcon(Icons.shopping_basket_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: largestExpenseRow,
        matching: find.byIcon(Icons.north_east_rounded),
      ),
      findsNothing,
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('shared action buttons have a 40px face and 48px hit area', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(brightness: Brightness.light),
        home: Scaffold(
          body: Column(
            children: [
              FilledButton(onPressed: () {}, child: const Text('Filled')),
              ElevatedButton(onPressed: () {}, child: const Text('Elevated')),
              OutlinedButton(onPressed: () {}, child: const Text('Outlined')),
              TextButton(onPressed: () {}, child: const Text('Text')),
            ],
          ),
        ),
      ),
    );

    for (final buttonType in [
      FilledButton,
      ElevatedButton,
      OutlinedButton,
      TextButton,
    ]) {
      final button = find.byType(buttonType);
      expect(
        tester.getSize(button).height,
        48,
        reason: '${buttonType.toString()} should keep a 48px hit area.',
      );
      expect(
        tester
            .getSize(
              find.descendant(of: button, matching: find.byType(Material)),
            )
            .height,
        40,
        reason: '${buttonType.toString()} should render a 40px face.',
      );
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('shows the empty Archived Accounts state', (tester) async {
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await testDatabase.close();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(testDatabase),
          archivedAccountsProvider.overrideWith(
            (ref) => Stream.value(<AccountRow>[]),
          ),
        ],
        child: const MaterialApp(home: ArchivedAccountsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Archived Accounts'), findsOneWidget);
    expect(find.text('No archived Accounts'), findsOneWidget);
    expect(
      find.textContaining('Accounts you archive will appear here'),
      findsOneWidget,
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets(
    'restores an archived Account from the Archived Accounts screen',
    (tester) async {
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await testDatabase.close();
      });

      final repository = AccountsRepository(testDatabase);
      final archivedId = await repository.createAccount(
        name: 'Archived test Account',
        description: 'Savings account',
      );
      await repository.archiveAccount(archivedId);
      final archivedAccount = (await repository.getAccount(archivedId))!;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(testDatabase),
            archivedAccountsProvider.overrideWith(
              (ref) => Stream.value([archivedAccount]),
            ),
          ],
          child: const MaterialApp(home: ArchivedAccountsPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Archived test Account'), findsOneWidget);
      expect(find.text('Savings account'), findsOneWidget);
      expect(find.text('1 Account'), findsOneWidget);

      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();

      final restored = await repository.getAccount(archivedId);
      expect(restored, isNotNull);
      expect(restored!.archivedAt, isNull);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets('launches the home dashboard with primary navigation', (
    tester,
  ) async {
    await pumpApp(tester);
    // Dashboard summaries are stream-backed; wait for the monthly expense
    // card instead of asserting before its first value has rendered.
    await pumpUntilFound(tester, find.textContaining('Spent in '));

    // Verify the refreshed dashboard hierarchy and approved content.
    expect(find.text('OVERVIEW'), findsOneWidget);
    expect(find.text('Your finances'), findsOneWidget);
    expect(find.text('A clear view of your money this month.'), findsOneWidget);
    expect(find.text('TOTAL ACCOUNT BALANCE'), findsOneWidget);
    expect(
      find.text('Across active Accounts · MyKhata excluded'),
      findsOneWidget,
    );
    // Home shows only this month's spending; the breakdown is in Reports.
    expect(find.byKey(const ValueKey('home-month-expense')), findsOneWidget);
    expect(find.text('Net cash flow'), findsNothing);
    expect(find.text('Spending by category'), findsNothing);

    // Verify the dashboard privacy control while the page is still at the top.
    // Later account and transaction assertions scroll the dashboard downward.
    final privacyToggle = find.byTooltip('Hide amounts');
    await tester.pumpAndSettle();
    await tester.ensureVisible(privacyToggle);
    expect(privacyToggle, findsOneWidget);
    await tester.tap(privacyToggle);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Show amounts'), findsOneWidget);

    final showAmountsToggle = find.byTooltip('Show amounts');
    await tester.ensureVisible(showAmountsToggle);
    await tester.tap(showAmountsToggle);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide amounts'), findsOneWidget);

    // The account section is below the monthly summary and quick actions.
    // Scroll the dashboard's vertical ListView before asserting its heading.
    await tester.scrollUntilVisible(
      find.text('Your Accounts'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Your Accounts'), findsOneWidget);

    // Recent transactions is below the account grid in the ListView, so
    // scroll it into the viewport before asserting its lazily built header.
    await tester.scrollUntilVisible(
      find.text('Recent transactions'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Recent transactions'), findsOneWidget);

    // Verify navigation through user-visible taps instead of inspecting
    // NavigationBar internals. This covers the actual destination behavior.
    for (final destination in [
      'Accounts',
      'Reports',
      'MyKhata',
      'More',
      'Home',
    ]) {
      await tester.tap(find.text(destination).last);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text(destination),
        ),
        findsOneWidget,
        reason: 'Selecting $destination should update the app bar title.',
      );
    }
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('shows and filters the refreshed Accounts overview', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text('Accounts').last);
    await tester.pumpAndSettle();

    expect(find.text('TOTAL ACCOUNT BALANCE'), findsOneWidget);
    expect(find.text('Your accounts'), findsOneWidget);
    expect(find.byTooltip('Archived accounts'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pump();
    expect(find.byTooltip('Show amounts'), findsOneWidget);

    final accountsList = find.ancestor(
      of: find.text('Your accounts'),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is ListView && widget.scrollDirection == Axis.vertical,
      ),
    );
    await tester.drag(accountsList, const Offset(0, -300));
    await tester.pumpAndSettle();
    await pumpUntilFound(tester, find.text('1 active account'));
    expect(find.text('1 active account'), findsOneWidget);
    expect(find.text('Widget test Account'), findsOneWidget);

    final accountSearchField = find.byType(TextField);
    await tester.ensureVisible(accountSearchField);
    await tester.enterText(accountSearchField, 'no matching account');
    await tester.pumpAndSettle();
    expect(find.text('No matching accounts'), findsOneWidget);
    expect(find.text('Try another name or clear your search.'), findsOneWidget);

    final clearSearchAction = find.text('Clear search');
    await tester.ensureVisible(clearSearchAction);
    await tester.pumpAndSettle();
    await tester.tap(clearSearchAction);
    await tester.pumpAndSettle();
    expect(find.text('Widget test Account'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('shares the dashboard privacy toggle with Account Details', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.pumpAndSettle();
    final dashboardHideToggle = find.byTooltip('Hide amounts');
    expect(dashboardHideToggle, findsOneWidget);
    await tester.tap(dashboardHideToggle);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Show amounts'), findsOneWidget);

    await tester.tap(find.text('Accounts').last);
    await tester.pumpAndSettle();
    await pumpUntilFound(tester, find.text('Widget test Account'));

    await tester.tap(find.text('Widget test Account'));
    await pumpUntilFound(tester, find.text('Balance breakdown'));
    await tester.pumpAndSettle();

    final detailsShowToggle = find.byTooltip('Show amounts');
    expect(detailsShowToggle, findsOneWidget);
    // Balance plus the four breakdown figures share one mask.
    expect(find.text(hiddenAmountMask), findsNWidgets(5));

    await tester.tap(detailsShowToggle);
    await tester.pumpAndSettle();

    expect(find.byTooltip('Hide amounts'), findsOneWidget);
    expect(find.text('₹0'), findsNWidgets(5));
    expect(find.text(hiddenAmountMask), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('opens Account Details from the Accounts grid', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('Accounts').last);
    await tester.pumpAndSettle();
    await pumpUntilFound(tester, find.text('Widget test Account'));

    await tester.tap(find.text('Widget test Account'));
    await pumpUntilFound(tester, find.text('Balance breakdown'));

    expect(find.text('CURRENT BALANCE'), findsOneWidget);
    expect(find.text('Balance breakdown'), findsOneWidget);
    expect(find.text('Opening balance'), findsOneWidget);
    expect(find.text('Total income'), findsOneWidget);
    expect(find.text('Total expenses'), findsOneWidget);
    expect(find.text('Transaction history'), findsOneWidget);
    expect(
      find.text('No transactions recorded for this account yet.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Edit account'), findsOneWidget);
    expect(find.byTooltip('Balance adjustments'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Manage balance adjustments'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final adjustmentsAction = find.widgetWithText(
      OutlinedButton,
      'Manage balance adjustments',
    );
    expect(adjustmentsAction, findsOneWidget);
    expect(tester.getSize(adjustmentsAction).height, 48);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets(
    'opens the add transaction form from the floating action button',
    (tester) async {
      await pumpApp(tester);

      await tester.tap(find.byTooltip('Add transaction'));
      await pumpUntilFound(tester, find.text('How much did you spend?'));

      expect(find.text('Add transaction'), findsOneWidget);
      expect(find.text('How much did you spend?'), findsOneWidget);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  Future<List<TransactionHistoryItem>> createHistoryItems(
    WidgetTester tester,
    List<
      ({
        String categoryId,
        String type,
        int amountPaise,
        DateTime date,
        String note,
      })
    >
    entries,
  ) async {
    final repository = TransactionsRepository(testDatabase);
    for (final entry in entries) {
      await repository.createTransaction(
        accountId: testAccount.id,
        categoryId: entry.categoryId,
        type: entry.type,
        amountPaise: entry.amountPaise,
        transactionDate: DateOnly.toUtcEpochMilliseconds(entry.date),
        note: entry.note,
      );
    }
    return await tester.runAsync(() => repository.watchHistory().first) ??
        <TransactionHistoryItem>[];
  }

  testWidgets('History month picker, search, filters and type controls work', (
    tester,
  ) async {
    await pumpApp(tester);
    await openHistory(tester);
    await tester.pumpAndSettle();

    expect(find.text('Monthly overview'), findsOneWidget);
    expect(find.text('INCOME'), findsOneWidget);
    expect(find.text('EXPENSES'), findsOneWidget);
    expect(find.byTooltip('Choose month'), findsOneWidget);
    expect(find.text('Search note, Account or amount'), findsOneWidget);
    expect(find.text('Filter'), findsOneWidget);
    expect(find.byTooltip('Open Trash'), findsOneWidget);

    await tester.tap(find.byTooltip('Choose month'));
    await tester.pumpAndSettle();
    expect(find.text('Choose month'), findsOneWidget);
    final otherMonth = DateTime.now().month == 1 ? 2 : 1;
    await tester.tap(
      find.byKey(ValueKey('history-month-${DateTime.now().year}-$otherMonth')),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        '${otherMonth == 1 ? 'January' : 'February'} ${DateTime.now().year}',
      ),
      findsOneWidget,
    );

    final searchField = find.byType(TextField);
    await tester.enterText(searchField, 'no matching search');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear search'), findsOneWidget);
    expect(find.text('No matching transactions'), findsOneWidget);
    expect(find.text('No transactions yet'), findsNothing);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();

    expect(find.text('All'), findsOneWidget);
    expect(find.text('Expense'), findsOneWidget);
    expect(find.text('Income'), findsOneWidget);
    await tester.tap(find.text('Expense'));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.tap(find.text('Income'));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.tap(find.text('All'));
    await tester.pump(const Duration(milliseconds: 220));

    await tester.tap(find.text('Filter'));
    await tester.pumpAndSettle();
    expect(find.text('Filter transactions'), findsOneWidget);
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Category'), findsOneWidget);
    expect(find.text('All Accounts'), findsOneWidget);
    expect(find.text('All Categories'), findsOneWidget);
    expect(
      find.widgetWithText(ChoiceChip, 'Widget test Account'),
      findsOneWidget,
    );
    expect(find.text('Clear'), findsOneWidget);
    expect(find.text('Apply'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Widget test Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    final accountChip = find.widgetWithText(InputChip, 'Widget test Account');
    expect(accountChip, findsOneWidget);
    expect(find.text('No matching transactions'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: accountChip,
        matching: find.byIcon(Icons.close_rounded),
      ),
    );
    await tester.pumpAndSettle();
    expect(accountChip, findsNothing);
    expect(find.text('No transactions yet'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('History projection resolves Groceries and Housing icons', (
    tester,
  ) async {
    final items = await createHistoryItems(tester, [
      (
        categoryId: '10000000-0000-4000-8000-000000000002',
        type: 'expense',
        amountPaise: 12500,
        date: DateTime.now(),
        note: 'Groceries icon row',
      ),
      (
        categoryId: '10000000-0000-4000-8000-000000000005',
        type: 'expense',
        amountPaise: 25000,
        date: DateTime.now(),
        note: 'Housing icon row',
      ),
    ]);
    await pumpApp(tester, historyItems: items);
    await openHistory(tester);

    final groceries = items.singleWhere(
      (item) => item.transaction.note == 'Groceries icon row',
    );
    final housing = items.singleWhere(
      (item) => item.transaction.note == 'Housing icon row',
    );
    final groceriesRow = find.byKey(
      ValueKey('history-row-${groceries.transaction.id}'),
    );
    final housingRow = find.byKey(
      ValueKey('history-row-${housing.transaction.id}'),
    );
    final groceriesBadge = find.descendant(
      of: groceriesRow,
      matching: find.byType(CategoryIconBadge),
    );
    final housingBadge = find.descendant(
      of: housingRow,
      matching: find.byType(CategoryIconBadge),
    );
    expect(
      find.descendant(
        of: groceriesBadge,
        matching: find.byIcon(Icons.shopping_basket_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: housingBadge,
        matching: find.byIcon(Icons.home_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: groceriesBadge,
        matching: find.byIcon(Icons.north_east_rounded),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: housingBadge,
        matching: find.byIcon(Icons.north_east_rounded),
      ),
      findsNothing,
    );
  });

  testWidgets('History groups Today and Yesterday with signed day net', (
    tester,
  ) async {
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);
    final yesterday = todayDate.subtract(const Duration(days: 1));
    final items = await createHistoryItems(tester, [
      (
        categoryId: '20000000-0000-4000-8000-000000000001',
        type: 'income',
        amountPaise: 50000,
        date: todayDate,
        note: 'Today income',
      ),
      (
        categoryId: '10000000-0000-4000-8000-000000000002',
        type: 'expense',
        amountPaise: 12500,
        date: todayDate,
        note: 'Today expense',
      ),
      (
        categoryId: '10000000-0000-4000-8000-000000000005',
        type: 'expense',
        amountPaise: 25000,
        date: yesterday,
        note: 'Yesterday expense',
      ),
      (
        categoryId: '20000000-0000-4000-8000-000000000001',
        type: 'income',
        amountPaise: 5000,
        date: yesterday,
        note: 'Yesterday income',
      ),
    ]);
    await pumpApp(tester, historyItems: items);
    await openHistory(tester);

    final todayKey = DateOnly.toUtcEpochMilliseconds(todayDate);
    final yesterdayKey = DateOnly.toUtcEpochMilliseconds(yesterday);
    expect(find.text('${DateOnly.format(todayKey)} (Today)'), findsOneWidget);
    expect(
      find.text('${DateOnly.format(yesterdayKey)} (Yesterday)'),
      findsOneWidget,
    );
    expect(find.text('+₹375'), findsOneWidget);
    expect(find.text('-₹200'), findsOneWidget);
    expect(
      tester
          .widget<AmountText>(find.byKey(ValueKey('history-day-net-$todayKey')))
          .color,
      AppColors.positive,
    );
    expect(
      tester
          .widget<AmountText>(
            find.byKey(ValueKey('history-day-net-$yesterdayKey')),
          )
          .color,
      AppColors.negative,
    );
  });

  testWidgets('History day cards keep rows visible and hit-testable', (
    tester,
  ) async {
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);
    final entries =
        <
          ({
            String categoryId,
            String type,
            int amountPaise,
            DateTime date,
            String note,
          })
        >[];
    for (var day = 0; day < 7; day++) {
      entries.add((
        categoryId: '10000000-0000-4000-8000-000000000002',
        type: 'expense',
        amountPaise: 12500,
        date: DateTime(
          todayDate.year,
          todayDate.month,
          math.max(1, todayDate.day - day),
        ),
        // Clamped to this month: History opens on the current month.
        note: 'History row $day',
      ));
    }
    final items = await createHistoryItems(tester, entries);
    await pumpApp(tester, historyItems: items);
    // Exercise the actual phone-width layout, not the larger shared test view.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    await openHistory(tester);

    expect(find.text('History row 0'), findsOneWidget);
    final firstRow = find.text('History row 0');
    expect(tester.getSize(firstRow).height, greaterThan(0));
    expect(firstRow.hitTestable(), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('history-scroll-view')),
      const Offset(0, -900),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final fifthRow = find.text('History row 5');
    final historyScrollable = find
        .descendant(
          of: find.byKey(const ValueKey('history-scroll-view')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      fifthRow,
      250,
      scrollable: historyScrollable,
    );
    expect(tester.getSize(fifthRow).height, greaterThan(0));
    expect(fifthRow.hitTestable(), findsOneWidget);
    await tester.tap(fifthRow);
    await pumpUntilFound(tester, find.text('Transaction details'));
    // Details opens a Drift-backed transaction stream; close it before the
    // widget-test binding checks for pending stream cleanup timers.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('History Top pill appears after scrolling and returns to top', (
    tester,
  ) async {
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);
    final entries =
        <
          ({
            String categoryId,
            String type,
            int amountPaise,
            DateTime date,
            String note,
          })
        >[];
    for (var day = 0; day < 40; day++) {
      entries.add((
        categoryId: '10000000-0000-4000-8000-000000000002',
        type: 'expense',
        amountPaise: 12500,
        date: DateTime(
          todayDate.year,
          todayDate.month,
          math.max(1, todayDate.day - day),
        ),
        // Clamped to this month: History opens on the current month.
        note: 'Top pill row $day',
      ));
    }
    final items = await createHistoryItems(tester, entries);
    await pumpApp(tester, historyItems: items);
    await openHistory(tester);

    await tester.drag(
      find.byKey(const ValueKey('history-scroll-view')),
      const Offset(0, -1600),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final topPill = find.byKey(const ValueKey('history-top-pill'));
    expect(topPill, findsOneWidget);
    await tester.tap(topPill);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(topPill, findsNothing);
    expect(find.text('Monthly overview'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('History expense progress is empty when income is zero', (
    tester,
  ) async {
    final items = await createHistoryItems(tester, [
      (
        categoryId: '10000000-0000-4000-8000-000000000002',
        type: 'expense',
        amountPaise: 25000,
        date: DateTime.now(),
        note: 'Only expense',
      ),
    ]);
    await pumpApp(tester, historyItems: items);
    await openHistory(tester);
    final progress = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('history-expense-progress')),
    );
    expect(progress.value, 0);
  });

  testWidgets('History active search never shows first-run empty state', (
    tester,
  ) async {
    await pumpApp(tester);
    await openHistory(tester);
    await tester.enterText(
      find.byType(TextField),
      'no transaction can match this',
    );
    await tester.pumpAndSettle();
    expect(find.text('No matching transactions'), findsOneWidget);
    expect(find.text('No transactions yet'), findsNothing);
    expect(find.text('Showing 0 of 0 transactions'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('History filtered count uses the selected date range', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final previousMonth = DateTime(now.year, now.month - 1, 1);
    final items = await createHistoryItems(tester, [
      (
        categoryId: '10000000-0000-4000-8000-000000000002',
        type: 'expense',
        amountPaise: 12500,
        date: today,
        note: 'Current month transaction',
      ),
      (
        categoryId: '10000000-0000-4000-8000-000000000002',
        type: 'expense',
        amountPaise: 25000,
        date: previousMonth,
        note: 'Previous month transaction',
      ),
    ]);
    await pumpApp(tester, historyItems: items);
    final from = DateOnly.toUtcEpochMilliseconds(previousMonth);
    final through = DateOnly.toUtcEpochMilliseconds(today);
    appRouter.go('/history?from=$from&through=$through');
    await pumpUntilFound(tester, find.text('Search note, Account or amount'));

    await tester.enterText(find.byType(TextField), 'no matching transaction');
    await tester.pump();

    expect(find.text('Showing 0 of 2 transactions'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('swiping a History row does not delete it', (tester) async {
    final category =
        await (testDatabase.select(testDatabase.categories)
              ..where((row) => row.type.equals('expense'))
              ..where((row) => row.name.equals('Food & Dining')))
            .getSingle();
    final transactionId = await TransactionsRepository(testDatabase)
        .createTransaction(
          accountId: testAccount.id,
          categoryId: category.id,
          type: 'expense',
          amountPaise: 12500,
          transactionDate: DateOnly.toUtcEpochMilliseconds(DateTime.now()),
          note: 'Swipe remains inert',
        );
    await pumpApp(tester, liveHistory: true);
    await openHistory(tester);
    await pumpUntilFound(tester, find.text('Swipe remains inert'));
    final row = find.byKey(ValueKey('history-row-$transactionId'));
    expect(row, findsOneWidget);
    expect(find.byType(Dismissible), findsNothing);
    await tester.fling(row, const Offset(-1000, 0), 2000);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Swipe remains inert'), findsOneWidget);
    await tester.runAsync(() async {
      final trash = await TransactionsRepository(
        testDatabase,
      ).watchTrash().first;
      expect(trash, isEmpty);
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('tapping a History row opens Transaction details', (
    tester,
  ) async {
    final category =
        await (testDatabase.select(testDatabase.categories)
              ..where((row) => row.type.equals('expense'))
              ..where((row) => row.name.equals('Food & Dining')))
            .getSingle();
    await TransactionsRepository(testDatabase).createTransaction(
      accountId: testAccount.id,
      categoryId: category.id,
      type: 'expense',
      amountPaise: 12500,
      transactionDate: DateTime.now().millisecondsSinceEpoch,
      note: 'Details route transaction',
    );

    await pumpApp(tester, liveHistory: true);
    await openHistory(tester);
    await pumpUntilFound(tester, find.text('Details route transaction'));

    await tester.tap(find.text('Details route transaction'));
    await pumpUntilFound(tester, find.text('Transaction details'));
    expect(find.text('Edit transaction'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }, timeout: const Timeout(Duration(seconds: 30)));

  Future<String> createDeleteTestTransaction(String note) async {
    final category =
        await (testDatabase.select(testDatabase.categories)
              ..where((row) => row.type.equals('expense'))
              ..where((row) => row.name.equals('Food & Dining')))
            .getSingle();
    return TransactionsRepository(testDatabase).createTransaction(
      accountId: testAccount.id,
      categoryId: category.id,
      type: 'expense',
      amountPaise: 12500,
      transactionDate: DateOnly.toUtcEpochMilliseconds(DateTime.now()),
      note: note,
    );
  }

  Future<void> tapDeleteAndConfirm(WidgetTester tester) async {
    final deleteButton = find.byKey(const ValueKey('transaction-delete'));
    await pumpUntilFound(tester, find.text('Edit transaction'));
    await tester.scrollUntilVisible(
      deleteButton,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(deleteButton);
    await pumpUntilFound(tester, find.text('Delete this transaction?'));
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
  }

  Future<int?> deletedAtOf(WidgetTester tester, String transactionId) async {
    int? deletedAt;
    await tester.runAsync(() async {
      final row = await (testDatabase.select(
        testDatabase.transactions,
      )..where((row) => row.id.equals(transactionId))).getSingle();
      deletedAt = row.deletedAt;
    });
    return deletedAt;
  }

  testWidgets('Details delete confirms, returns, and Undo restores it', (
    tester,
  ) async {
    final transactionId = await createDeleteTestTransaction(
      'Details delete transaction',
    );

    await pumpApp(tester, liveHistory: true);
    appRouter.push('/transaction/$transactionId');
    await tapDeleteAndConfirm(tester);

    await pumpUntilFound(tester, find.text('Transaction moved to Trash'));
    // Let the Details route finish its exit transition.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Transaction details'), findsNothing);
    expect(find.text('Home'), findsWidgets);
    expect(await deletedAtOf(tester, transactionId), isNotNull);

    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(await deletedAtOf(tester, transactionId), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Details delete from a deep link falls back to Home', (
    tester,
  ) async {
    final transactionId = await createDeleteTestTransaction(
      'Deep link delete transaction',
    );

    await pumpApp(tester, liveHistory: true);
    // go() replaces the stack, as a notification or deep link would.
    appRouter.go('/transaction/$transactionId');
    await pumpUntilFound(tester, find.text('Transaction details'));
    expect(appRouter.canPop(), isFalse);
    await tapDeleteAndConfirm(tester);

    await pumpUntilFound(tester, find.text('Transaction moved to Trash'));
    // Let the Details route finish its exit transition.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Transaction details'), findsNothing);
    expect(await deletedAtOf(tester, transactionId), isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Hide amounts masks History and Transaction details', (
    tester,
  ) async {
    final category =
        await (testDatabase.select(testDatabase.categories)
              ..where((row) => row.type.equals('expense'))
              ..where((row) => row.name.equals('Food & Dining')))
            .getSingle();
    await TransactionsRepository(testDatabase).createTransaction(
      accountId: testAccount.id,
      categoryId: category.id,
      type: 'expense',
      amountPaise: 12500,
      transactionDate: DateTime.now().millisecondsSinceEpoch,
      note: 'Masked transaction',
    );

    await pumpApp(tester, liveHistory: true, amountsHidden: true);
    await openHistory(tester);
    await pumpUntilFound(tester, find.text('Masked transaction'));

    // Income, expense, day-net and transaction amounts are all masked.
    expect(find.text(hiddenAmountMask), findsNWidgets(4));
    expect(find.textContaining('125'), findsNothing);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('amount hidden')), findsWidgets);
    semantics.dispose();

    await tester.tap(find.text('Masked transaction'));
    await pumpUntilFound(tester, find.text('Transaction details'));
    // History stays mounted under the pushed route: its 4 plus Details' 1.
    expect(find.text(hiddenAmountMask), findsNWidgets(5));
    expect(find.textContaining('125'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('future-dated transactions show as Scheduled and Upcoming', (
    tester,
  ) async {
    final category =
        await (testDatabase.select(testDatabase.categories)
              ..where((row) => row.type.equals('expense'))
              ..where((row) => row.name.equals('Food & Dining')))
            .getSingle();
    final now = DateTime.now();
    final transactionId = await TransactionsRepository(testDatabase)
        .createTransaction(
          accountId: testAccount.id,
          categoryId: category.id,
          type: 'expense',
          amountPaise: 9900,
          transactionDate: DateOnly.toUtcEpochMilliseconds(
            DateTime(now.year, now.month, now.day + 3),
          ),
          note: 'Scheduled rent',
        );

    await pumpApp(tester, liveHistory: true);
    await pumpUntilFound(tester, find.textContaining('Spent in '));
    await tester.scrollUntilVisible(
      find.text('Upcoming'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('1 scheduled · next on'), findsOneWidget);
    // Recent transactions only list money that has already moved.
    expect(find.text('Scheduled rent'), findsNothing);

    appRouter.push('/transaction/$transactionId');
    await pumpUntilFound(tester, find.text('Transaction details'));
    await pumpUntilFound(tester, find.text('Scheduled'));
    expect(find.textContaining('Counts towards balances from'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('main screens lay out without overflow at large font sizes', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpApp(tester);
    await pumpUntilFound(tester, find.textContaining('Spent in '));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Accounts').last);
    await pumpUntilFound(tester, find.text('Widget test Account'));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Home').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Add transaction'));
    await pumpUntilFound(tester, find.text('How much did you spend?'));
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('back on a non-Home tab returns to Home', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Reports').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.widgetWithText(AppBar, 'Reports'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.widgetWithText(AppBar, 'Home'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('leaving Add Transaction with input asks before discarding', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Add transaction'));
    await pumpUntilFound(tester, find.text('How much did you spend?'));

    // An untouched form leaves without a prompt.
    await tester.binding.handlePopRoute();
    await pumpUntilFound(tester, find.widgetWithText(AppBar, 'Home'));
    expect(find.text('Discard changes?'), findsNothing);
    // Let the closing route finish so later finders hit the new page.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byTooltip('Add transaction'));
    await pumpUntilFound(tester, find.text('How much did you spend?'));
    await tester.enterText(
      find.byKey(const ValueKey('add-transaction-amount-input')),
      '250',
    );
    await tester.pump();

    await tester.binding.handlePopRoute();
    await pumpUntilFound(tester, find.text('Discard changes?'));

    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('How much did you spend?'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await pumpUntilFound(tester, find.text('Discard changes?'));
    await tester.tap(find.text('Discard'));
    // Dialog close, guard rebuild, then the page's exit transition.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('How much did you spend?'), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('switches the transaction form from expense to income', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip('Add transaction'));
    await pumpUntilFound(tester, find.text('How much did you spend?'));

    final incomeSegment = find.byKey(
      const ValueKey('transaction-kind-income-unselected'),
    );
    expect(incomeSegment, findsOneWidget);
    await tester.tap(incomeSegment);
    await pumpUntilFound(tester, find.text('How much did you receive?'));

    expect(find.text('How much did you receive?'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));
  testWidgets('transaction form follows approved field order and date label', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Add transaction'));
    await pumpUntilFound(tester, find.text('How much did you spend?'));
    final formListViewFinder = find.descendant(
      of: find.byType(Form),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is ListView && widget.scrollDirection == Axis.vertical,
      ),
    );
    expect(formListViewFinder, findsOneWidget);
    final formListView = tester.widget<ListView>(formListViewFinder);
    final children =
        (formListView.childrenDelegate as SliverChildListDelegate).children;
    final fieldOrder = <String>[
      'add-transaction-account',
      'add-transaction-date',
      'add-transaction-note',
      'add-transaction-amount',
      'add-transaction-category',
    ];
    final fieldIndexes = fieldOrder.map((key) {
      return children.indexWhere((child) => child.key == ValueKey(key));
    }).toList();
    expect(fieldIndexes.every((index) => index >= 0), isTrue);
    for (var index = 0; index < fieldIndexes.length - 1; index++) {
      expect(fieldIndexes[index], lessThan(fieldIndexes[index + 1]));
    }

    expect(find.text('Today'), findsOneWidget);
    expect(find.text('What was this transaction for?'), findsOneWidget);
    expect(find.text('Save transaction'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));
  testWidgets('Home income shortcut opens a preselected income form', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text('Income').last);
    await pumpUntilFound(tester, find.text('How much did you receive?'));

    expect(
      find.byKey(const ValueKey('transaction-kind-income-selected')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('transaction-kind-expense-unselected')),
      findsOneWidget,
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Add Transaction quick-add preserves paise and Indian grouping', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip('Add transaction'));
    await pumpUntilFound(tester, find.text('How much did you spend?'));

    final quickAddTops = [
      tester.getTopLeft(find.text('+100')).dy,
      tester.getTopLeft(find.text('+500')).dy,
      tester.getTopLeft(find.text('+1,000')).dy,
    ];
    expect(quickAddTops[0], quickAddTops[1]);
    expect(quickAddTops[1], quickAddTops[2]);

    final amountField = find.byKey(
      const ValueKey('add-transaction-amount-input'),
    );
    await tester.enterText(amountField, '10.50');
    await tester.pump();
    await tester.tap(find.text('+100'));
    await tester.pump();

    expect(
      tester.widget<TextFormField>(amountField).controller!.text,
      '110.50',
    );

    await tester.enterText(amountField, '100000');
    await tester.pump();
    expect(
      tester.widget<TextFormField>(amountField).controller!.text,
      '1,00,000',
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Add Transaction amount input enforces the 12-digit limit', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip('Add transaction'));
    await pumpUntilFound(tester, find.text('How much did you spend?'));

    final amountField = find.byKey(
      const ValueKey('add-transaction-amount-input'),
    );
    await tester.enterText(amountField, '999999999999');
    await tester.pump();
    final before = tester.widget<TextFormField>(amountField).controller!.text;

    await tester.tap(find.text('+100'));
    await tester.pump();

    expect(tester.widget<TextFormField>(amountField).controller!.text, before);
    expect(find.textContaining('Maximum amount is'), findsOneWidget);

    await tester.enterText(amountField, '1000000000000');
    await tester.pump();
    expect(tester.widget<TextFormField>(amountField).controller!.text, before);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets(
    'Add Transaction amount typing keeps 28px prominence and captures screenshot',
    (tester) async {
      await pumpApp(tester);
      await tester.tap(find.byTooltip('Add transaction'));
      await pumpUntilFound(tester, find.text('How much did you spend?'));

      final amountField = find.byKey(
        const ValueKey('add-transaction-amount-input'),
      );
      await tester.ensureVisible(amountField);
      await tester.enterText(amountField, '12,500.75');
      await tester.pump(const Duration(milliseconds: 200));

      // TextFormField is a FormField wrapper; its visual text style and
      // decoration belong to the rendered EditableText and InputDecorator.
      // Inspect those concrete widgets instead of reading nonexistent
      // TextFormField.style/decoration properties.
      final amountEditableText = tester.widget<EditableText>(
        find.descendant(of: amountField, matching: find.byType(EditableText)),
      );
      expect(
        amountEditableText.style.fontSize,
        AppTypography.amountInput.fontSize,
      );
      final amountDecoration = tester
          .widget<InputDecorator>(
            find.descendant(
              of: amountField,
              matching: find.byType(InputDecorator),
            ),
          )
          .decoration;
      expect(
        amountDecoration.hintStyle?.fontSize,
        AppTypography.amountInput.fontSize,
      );
      expect(
        tester.widget<TextFormField>(amountField).controller!.text,
        '12,500.75',
      );

      final noteFieldFinder = find.byKey(
        const ValueKey('add-transaction-note-input'),
      );
      final noteDecoration = tester
          .widget<InputDecorator>(
            find.descendant(
              of: noteFieldFinder,
              matching: find.byType(InputDecorator),
            ),
          )
          .decoration;
      expect(noteDecoration.filled, isFalse);
      expect(noteDecoration.fillColor, Colors.transparent);
      expect(noteDecoration.border, InputBorder.none);

      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('app-screenshot-boundary')),
      );
      // Image encoding and file I/O are real async work; run them outside
      // the widget test's FakeAsync zone so they can complete.
      final bytes = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        if (data != null) {
          final screenshot = File(
            'build/screenshots/add_transaction_amount_typing.png',
          );
          await screenshot.parent.create(recursive: true);
          await screenshot.writeAsBytes(data.buffer.asUint8List());
        }
        return data;
      });
      expect(bytes, isNotNull);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets(
    'Add Transaction has no-active-Account empty state and Add account CTA',
    (tester) async {
      await pumpApp(tester, accountRows: <AccountRow>[]);

      await tester.tap(find.byTooltip('Add transaction'));
      await pumpUntilFound(tester, find.text('No active accounts'));

      // Home's own "Add account" empty state stays mounted underneath.
      expect(
        find.descendant(
          of: find.byType(AddTransactionPage),
          matching: find.text('Add account'),
        ),
        findsOneWidget,
      );
      expect(find.text('Save transaction'), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets(
    'Add Transaction Account chips scroll and keep the selected chip visible',
    (tester) async {
      final rows = <AccountRow>[testAccount];
      await tester.runAsync(() async {
        for (var index = 2; index <= 7; index++) {
          final id = await AccountsRepository(
            testDatabase,
          ).createAccount(name: 'Account $index');
          rows.add((await AccountsRepository(testDatabase).getAccount(id))!);
        }
      });

      await pumpApp(tester, accountRows: rows);
      await tester.tap(find.byTooltip('Add transaction'));
      await pumpUntilFound(tester, find.text('Account'));
      final accountList = find.byType(ListView).last;
      await tester.drag(accountList, const Offset(-1200, 0));
      await tester.pumpAndSettle();
      await pumpUntilFound(tester, find.text('Account 7'));

      await tester.ensureVisible(find.text('Account 7'));
      await tester.pump();
      await tester.tap(find.text('Account 7'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Account 7'), findsOneWidget);
      expect(
        tester
            .getRect(find.text('Account 7'))
            .overlaps(tester.getRect(find.byType(ListView).last)),
        isTrue,
      );
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets(
    'Add Transaction saves integer paise with the selected transaction type',
    (tester) async {
      final completion = Completer<String>();
      final repository = _RecordingTransactionsRepository(
        testDatabase,
        completion: completion,
      );
      await pumpApp(tester, includeCategories: true, repository: repository);

      await tester.tap(find.byTooltip('Add transaction'));
      await pumpUntilFound(tester, find.text('How much did you spend?'));
      await tester.tap(
        find.byKey(const ValueKey('transaction-kind-income-unselected')),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await openCategoryDropdown(tester);
      await searchCategoryInMenu(tester, 'Salary');
      await tester.tap(find.text('Salary').last);
      await tester.pumpAndSettle();
      await scrollFormToTop(tester);
      await tester.enterText(find.byType(TextFormField), '1,250.50');
      await tester.pump();
      await tester.tap(find.text('Save transaction'));
      await tester.pump();
      expect(repository.saveCalls, 1);
      await tester.tap(find.byType(PrimaryButton));
      await tester.pump();
      expect(repository.saveCalls, 1);
      completion.complete('recorded-transaction');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));

      expect(repository.savedType, 'income');
      expect(repository.savedAmountPaise, 125050);
      expect(repository.savedAccountId, testAccount.id);
      final storedDate = DateTime.fromMillisecondsSinceEpoch(
        repository.savedTransactionDate!,
        isUtc: true,
      );
      expect(storedDate.hour, 0);
      expect(storedDate.minute, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets(
    'Add Transaction Yesterday displays DD MMM YYYY rather than Yesterday',
    (tester) async {
      await pumpApp(tester);

      await tester.tap(find.byTooltip('Add transaction'));
      await pumpUntilFound(tester, find.text('Today'));
      await tester.tap(find.text('Yesterday'));
      await tester.pump();

      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              RegExp(
                r'^\d{2} [A-Z][a-z]{2} \d{4}$',
              ).hasMatch(widget.data ?? ''),
        ),
        findsOneWidget,
      );
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets(
    'Add Transaction categories follow the selected Expense or Income type',
    (tester) async {
      await pumpApp(tester, includeCategories: true);

      await tester.tap(find.byTooltip('Add transaction'));
      await pumpUntilFound(tester, find.text('How much did you spend?'));
      await openCategoryDropdown(tester);
      expect(find.text('Education'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Education')).dy,
        lessThan(tester.getTopLeft(find.text('Food & Dining').last).dy),
      );
      expect(find.text('Food & Dining'), findsWidgets);
      expect(find.text('Salary'), findsNothing);
      await tester.tap(find.text('Food & Dining').last);
      await tester.pumpAndSettle();

      await scrollFormToTop(tester);
      await tester.tap(
        find.byKey(const ValueKey('transaction-kind-income-unselected')),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await openCategoryDropdown(tester);
      await searchCategoryInMenu(tester, 'Salary');

      expect(find.text('Food & Dining'), findsNothing);
      expect(find.text('Salary'), findsWidgets);
      await tester.tap(find.text('Salary').last);
      await tester.pumpAndSettle();

      await scrollFormToTop(tester);
      await tester.tap(
        find.byKey(const ValueKey('transaction-kind-expense-unselected')),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await openCategoryDropdown(tester);
      expect(find.text('Food & Dining'), findsWidgets);
      expect(find.text('Salary'), findsNothing);
      await tester.tap(find.text('Food & Dining').last);
      await tester.pumpAndSettle();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets('Add Transaction saves under Others when no category is picked', (
    tester,
  ) async {
    final completion = Completer<String>();
    final repository = _RecordingTransactionsRepository(
      testDatabase,
      completion: completion,
    );
    await pumpApp(tester, includeCategories: true, repository: repository);

    await tester.tap(find.byTooltip('Add transaction'));
    await pumpUntilFound(tester, find.text('How much did you spend?'));
    await tester.enterText(
      find.byKey(const ValueKey('add-transaction-amount-input')),
      '75',
    );
    await tester.pump();
    await tester.tap(find.text('Save transaction'));
    await tester.pump();
    completion.complete('recorded-transaction');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));

    expect(repository.saveCalls, 1);
    expect(repository.savedCategoryId, '10000000-0000-4000-8000-000000000016');
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Add Transaction shows amount errors below the amount box', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Add transaction'));
    await pumpUntilFound(tester, find.text('How much did you spend?'));

    await tester.tap(find.text('Save transaction'));
    await tester.pump();

    final error = find.byKey(const ValueKey('add-transaction-amount-error'));
    expect(error, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('add-transaction-amount-input')),
        matching: find.textContaining('Enter an amount'),
      ),
      findsNothing,
    );
    expect(
      tester.getTopLeft(error).dy,
      greaterThan(
        tester
            .getBottomLeft(
              find.byKey(const ValueKey('add-transaction-amount-input')),
            )
            .dy,
      ),
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Account Details opens Add Transaction for that account', (
    tester,
  ) async {
    await pumpApp(tester);
    appRouter.push('/accounts/${testAccount.id}');
    final button = find.byKey(
      const ValueKey('account-details-add-transaction'),
    );
    await pumpUntilFound(tester, button);
    // Let the push transition finish so the button is hittable.
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(button);
    await pumpUntilFound(tester, find.text('How much did you spend?'));

    expect(
      tester
          .widget<AddTransactionPage>(find.byType(AddTransactionPage))
          .initialAccountId,
      testAccount.id,
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Account Details uses the shared transaction tile and FAB', (
    tester,
  ) async {
    await TransactionsRepository(testDatabase).createTransaction(
      accountId: testAccount.id,
      categoryId: '10000000-0000-4000-8000-000000000002',
      type: 'expense',
      amountPaise: 12500,
      transactionDate: DateTime.utc(
        DateTime.now().year,
        DateTime.now().month,
        DateTime.now().day,
      ).millisecondsSinceEpoch,
      note: 'Account details row',
    );
    final historyItems =
        await tester.runAsync(
          () => TransactionsRepository(testDatabase).watchHistory().first,
        ) ??
        <TransactionHistoryItem>[];
    await pumpApp(tester, historyItems: historyItems);
    appRouter.push('/accounts/${testAccount.id}');
    final tile = find.byType(TransactionListTile);
    await pumpUntilFound(tester, find.text('Transaction history'));
    await tester.pump(const Duration(seconds: 1));
    await tester.scrollUntilVisible(
      tile,
      300,
      scrollable: find.byType(Scrollable).last,
    );

    expect(tile, findsOneWidget);
    // No card nested inside another card.
    expect(
      find.descendant(of: tile, matching: find.byType(Card)),
      findsNothing,
    );
    expect(
      find.descendant(of: tile, matching: find.byType(CategoryIconBadge)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: tile,
        matching: find.byTooltip('Transaction actions'),
      ),
      findsOneWidget,
    );
    // Same round FAB as the rest of the app, not an extended labelled one.
    final fab = find.byKey(const ValueKey('account-details-add-transaction'));
    expect(fab, findsOneWidget);
    expect(tester.widget(fab), isA<AddTransactionFab>());
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets(
    'Add Transaction note counter appears only after 400 characters',
    (tester) async {
      await pumpApp(tester);

      await tester.tap(find.byTooltip('Add transaction'));
      await pumpUntilFound(tester, find.text('What was this transaction for?'));

      final noteField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText == 'What was this transaction for?',
      );
      await tester.enterText(noteField, 'a' * 400);
      await tester.pump();
      expect(find.text('400/500'), findsNothing);

      await tester.enterText(noteField, 'a' * 401);
      await tester.pump();
      expect(find.text('401/500'), findsOneWidget);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets('MyKhata and More tabs replace the placeholders', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('MyKhata').last);
    await pumpUntilFound(tester, find.text('Start your khata'));
    expect(find.byTooltip('Add khata entry'), findsOneWidget);
    expect(find.byTooltip('Add transaction'), findsNothing);
    expect(find.text('Feature implementation is pending.'), findsNothing);

    await tester.tap(find.text('More').last);
    await pumpUntilFound(tester, find.text('Private by design'));
    // Let Scaffold finish the FAB exit animation.
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.text('Feature implementation is pending.'), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 30)));

  Future<void> seedExpense(String note, int paise, {int daysAgo = 0}) async {
    final category =
        await (testDatabase.select(testDatabase.categories)
              ..where((row) => row.type.equals('expense'))
              ..where((row) => row.name.equals('Food & Dining')))
            .getSingle();
    final now = DateTime.now();
    await TransactionsRepository(testDatabase).createTransaction(
      accountId: testAccount.id,
      categoryId: category.id,
      type: 'expense',
      amountPaise: paise,
      transactionDate: DateOnly.toUtcEpochMilliseconds(
        DateTime(now.year, now.month, now.day - daysAgo),
      ),
      note: note,
    );
  }

  testWidgets('Home expense card opens this month in Simple Reports', (
    tester,
  ) async {
    await seedExpense('Card lunch', 12345);
    await seedExpense('Old dinner', 5000, daysAgo: 40);

    await pumpApp(tester, liveHistory: true);
    final card = find.byKey(const ValueKey('home-month-expense'));
    await pumpUntilFound(
      tester,
      find.descendant(of: card, matching: find.text('₹123.45')),
    );

    await tester.tap(card);
    await pumpUntilFound(tester, find.text('Expenses this month'));
    expect(find.byType(SimpleReportsPage), findsOneWidget);
    expect(find.text('₹123.45'), findsWidgets);

    // Moving Reports elsewhere, then tapping again, returns to this month.
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final picker = find.byKey(const ValueKey('simple-report-month-picker'));
    final current = months[DateTime.now().month - 1];
    final previous = months[(DateTime.now().month + 10) % 12];
    expect(
      find.descendant(of: picker, matching: find.text(current)),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.descendant(of: picker, matching: find.text(previous)),
      findsOneWidget,
    );
    await tester.tap(find.text('Home').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(card);
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.descendant(of: picker, matching: find.text(current)),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Reports defaults to Detailed and Simple summary switches back', (
    tester,
  ) async {
    await seedExpense('Simple expense', 12345);
    final incomeCategories = await (testDatabase.select(
      testDatabase.categories,
    )..where((row) => row.type.equals('income'))).get();
    final incomeCategory = incomeCategories.first;
    final now = DateTime.now();
    await TransactionsRepository(testDatabase).createTransaction(
      accountId: testAccount.id,
      categoryId: incomeCategory.id,
      type: 'income',
      amountPaise: 50000,
      transactionDate: DateOnly.toUtcEpochMilliseconds(now),
      note: 'Simple income',
    );
    final items = await tester.runAsync(
      () => TransactionsRepository(testDatabase).watchHistory().first,
    );
    await pumpApp(tester, historyItems: items);
    await tester.tap(find.text('Reports').last);
    await pumpUntilFound(tester, find.byType(ReportsPage));
    await pumpUntilFound(tester, find.text('Try Simple view'));
    expect(find.text('Include scheduled'), findsOneWidget);

    await tester.tap(find.text('Try Simple view'));
    await pumpUntilFound(tester, find.text('Month'));
    final simpleReports = find.byType(SimpleReportsPage);
    final categoryHeader = find.descendant(
      of: simpleReports,
      matching: find.text('Spending by category'),
    );
    final reportsScrollable = find
        .descendant(
          of: find.byType(ReportsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.ensureVisible(find.text('Month'));
    expect(find.text('Month'), findsOneWidget);
    expect(find.text('Year'), findsOneWidget);
    expect(find.text('All time'), findsOneWidget);
    await tester.ensureVisible(find.text('Expenses this month'));
    expect(find.text('Expenses this month'), findsOneWidget);
    expect(find.text('₹123.45'), findsWidgets);
    expect(find.text('₹500'), findsWidgets);
    expect(find.text('+₹376.55'), findsWidgets);
    await tester.scrollUntilVisible(
      categoryHeader,
      240,
      scrollable: reportsScrollable,
    );
    expect(categoryHeader, findsOneWidget);
    expect(find.text('Txns'), findsOneWidget);
    expect(find.text('Expense %'), findsOneWidget);
    await tester.ensureVisible(find.text('Income').last);
    await tester.tap(find.text('Income').last);
    await tester.pump();
    final incomeCategoryLabel = find.descendant(
      of: simpleReports,
      matching: find.text(incomeCategory.name),
    );
    await tester.scrollUntilVisible(
      incomeCategoryLabel,
      240,
      scrollable: reportsScrollable,
    );
    expect(incomeCategoryLabel, findsOneWidget);
    await tester.ensureVisible(find.text('Spending').last);
    await tester.tap(find.text('Spending').last);
    await tester.pump();
    await tester.drag(reportsScrollable, const Offset(0, 900));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Year'));
    await tester.tap(find.text('Year'));
    await tester.pump();
    await tester.ensureVisible(find.textContaining('Expenses in '));
    await tester.scrollUntilVisible(
      categoryHeader,
      240,
      scrollable: reportsScrollable,
    );
    expect(categoryHeader, findsOneWidget);
    expect(find.text('Txns'), findsOneWidget);
    await tester.drag(reportsScrollable, const Offset(0, 900));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('All time'));
    await tester.tap(find.text('All time'));
    await tester.pump();
    await tester.ensureVisible(find.text('Expenses, all time'));
    await tester.scrollUntilVisible(
      categoryHeader,
      240,
      scrollable: reportsScrollable,
    );
    expect(categoryHeader, findsOneWidget);
    expect(find.text('Txns'), findsOneWidget);
    await tester.drag(reportsScrollable, const Offset(0, 900));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Month'));
    await tester.tap(find.text('Month'));
    await tester.pump();
    await tester.ensureVisible(find.text('Expenses this month'));
    await tester.scrollUntilVisible(
      find.text('Switch to detailed view'),
      250,
      scrollable: reportsScrollable,
    );
    await pumpUntilFound(tester, find.text('Switch to detailed view'));
    expect(
      await tester.runAsync(
        () => SettingsRepository(
          testDatabase,
        ).watchValue(reportsViewModeSettingKey).first,
      ),
      'simple',
    );

    await tester.tap(find.text('Switch to detailed view'));
    await pumpUntilFound(tester, find.text('Include scheduled'));
    expect(
      await tester.runAsync(
        () => SettingsRepository(
          testDatabase,
        ).watchValue(reportsViewModeSettingKey).first,
      ),
      'detailed',
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Simple Reports masks all monetary values when hidden', (
    tester,
  ) async {
    await seedExpense('Hidden report expense', 12345);
    final items = await tester.runAsync(
      () => TransactionsRepository(testDatabase).watchHistory().first,
    );
    await pumpApp(tester, historyItems: items, amountsHidden: true);
    await tester.tap(find.text('Reports').last);
    await pumpUntilFound(tester, find.text('Try Simple view'));
    await tester.tap(find.text('Try Simple view'));
    final reportsScrollable = find
        .descendant(
          of: find.byType(ReportsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Switch to detailed view'),
      250,
      scrollable: reportsScrollable,
    );
    await pumpUntilFound(tester, find.text('Switch to detailed view'));
    expect(find.text(hiddenAmountMask), findsWidgets);
    expect(find.text('₹123.45'), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Simple Reports month and year labels open jump pickers', (
    tester,
  ) async {
    final today = DateTime.utc(2026, 11, 28).millisecondsSinceEpoch;
    final items = [
      _reportHistoryItem(
        id: 'november-expense',
        date: DateTime.utc(2026, 11, 4).millisecondsSinceEpoch,
        accountId: testAccount.id,
        category: 'Food & Dining',
        amountPaise: 2500,
        note: 'November expense',
      ),
      _reportHistoryItem(
        id: 'october-expense',
        date: DateTime.utc(2026, 10, 4).millisecondsSinceEpoch,
        accountId: testAccount.id,
        category: 'Food & Dining',
        amountPaise: 5000,
        note: 'October expense',
      ),
      _reportHistoryItem(
        id: '2025-expense',
        date: DateTime.utc(2025, 10, 4).millisecondsSinceEpoch,
        accountId: testAccount.id,
        category: 'Food & Dining',
        amountPaise: 7500,
        note: '2025 expense',
      ),
    ];
    await pumpApp(tester, historyItems: items, today: today);
    await tester.tap(find.text('Reports').last);
    await pumpUntilFound(tester, find.text('Try Simple view'));
    await tester.tap(find.text('Try Simple view'));
    await pumpUntilFound(
      tester,
      find.byKey(const ValueKey('simple-report-month-picker')),
    );

    await tester.tap(find.byKey(const ValueKey('simple-report-month-picker')));
    await pumpUntilFound(tester, find.text('Choose month'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('simple-report-month-option-12')),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(
      find.byKey(const ValueKey('simple-report-month-option-10')),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('simple-report-month-picker')),
        matching: find.text('October'),
      ),
      findsOneWidget,
    );
    expect(find.text('₹50'), findsWidgets);

    await tester.tap(
      find.byKey(const ValueKey('simple-report-month-year-picker')),
    );
    await pumpUntilFound(tester, find.text('Choose year'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('simple-report-year-option-2025')),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('simple-report-month-picker')),
        matching: find.text('October'),
      ),
      findsOneWidget,
    );
    expect(find.text('2025'), findsWidgets);

    await tester.tap(find.text('Year'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('simple-report-year-picker')));
    await pumpUntilFound(tester, find.text('Choose year'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('simple-report-year-option-2026')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Expenses in 2026'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets(
    'Simple Reports calendar and category drilldowns stay within report filters',
    (tester) async {
      final today = DateTime.utc(2026, 11, 28).millisecondsSinceEpoch;
      final selectedDay = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
      final items = [
        _reportHistoryItem(
          id: 'lunch',
          date: selectedDay,
          accountId: testAccount.id,
          category: 'Food & Dining',
          amountPaise: 18000,
          note: 'Lunch',
        ),
        _reportHistoryItem(
          id: 'dinner',
          date: DateTime.utc(2026, 11, 16).millisecondsSinceEpoch,
          accountId: testAccount.id,
          category: 'Food & Dining',
          amountPaise: 12000,
          note: 'Dinner',
        ),
        _reportHistoryItem(
          id: 'salary',
          date: selectedDay,
          accountId: testAccount.id,
          category: 'Salary',
          amountPaise: 50000,
          type: 'income',
          note: 'Salary',
        ),
        _reportHistoryItem(
          id: 'old-meal',
          date: DateTime.utc(2026, 10, 20).millisecondsSinceEpoch,
          accountId: testAccount.id,
          category: 'Food & Dining',
          amountPaise: 40000,
          note: 'Old meal',
        ),
        _reportHistoryItem(
          id: 'future-meal',
          date: DateTime.utc(2026, 11, 29).millisecondsSinceEpoch,
          accountId: testAccount.id,
          category: 'Food & Dining',
          amountPaise: 99000,
          note: 'Future meal',
        ),
      ];
      await pumpApp(tester, historyItems: items, today: today);
      await tester.tap(find.text('Reports').last);
      await pumpUntilFound(tester, find.text('Try Simple view'));
      await tester.tap(find.text('Try Simple view'));
      await pumpUntilFound(tester, find.text('Month'));

      final dayCalendar = find.byKey(
        const ValueKey('simple-report-day-calendar'),
      );
      final reportsScrollable = find
          .descendant(
            of: find.byType(ReportsPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        dayCalendar,
        240,
        scrollable: reportsScrollable,
      );
      expect(find.text('Day by day'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Week by week'),
        240,
        scrollable: reportsScrollable,
      );
      expect(find.text('Week by week'), findsOneWidget);
      final selectedDayFinder = find.byKey(
        ValueKey('simple-report-day-$selectedDay'),
      );
      await tester.scrollUntilVisible(
        selectedDayFinder,
        240,
        scrollable: reportsScrollable,
      );
      await tester.tap(selectedDayFinder);
      await pumpUntilFound(tester, find.byType(SimpleReportTransactionsSheet));
      await tester.pumpAndSettle();
      expect(find.text('Fri 20 Nov'), findsOneWidget);
      expect(find.text('Lunch'), findsOneWidget);
      expect(find.text('Salary'), findsOneWidget);
      expect(find.text('Dinner'), findsNothing);
      expect(find.byType(HistoryScreen), findsNothing);
      await tester.tap(find.byTooltip('Close transactions'));
      await tester.pump(const Duration(milliseconds: 300));

      final categoryRow = find.byKey(
        const ValueKey('simple-category-row-Food & Dining'),
      );
      await tester.scrollUntilVisible(
        categoryRow,
        240,
        scrollable: reportsScrollable,
      );
      await tester.tap(categoryRow);
      await pumpUntilFound(tester, find.byType(SimpleReportTransactionsSheet));
      await tester.pumpAndSettle();
      expect(find.text('Food & Dining'), findsWidgets);
      expect(find.text('Lunch'), findsOneWidget);
      expect(find.text('Dinner'), findsOneWidget);
      expect(find.text('Salary'), findsNothing);
      expect(find.text('Old meal'), findsNothing);
      expect(find.text('Future meal'), findsNothing);
      expect(find.byType(HistoryScreen), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  testWidgets('Simple category table aligns short totals to numeric columns', (
    tester,
  ) async {
    final today = DateTime.utc(2026, 11, 28).millisecondsSinceEpoch;
    final items = [
      _reportHistoryItem(
        id: 'small-food',
        date: DateTime.utc(2026, 11, 3).millisecondsSinceEpoch,
        accountId: testAccount.id,
        category: 'Food & Dining',
        amountPaise: 100,
        note: 'Small amount',
      ),
      _reportHistoryItem(
        id: 'small-grocery',
        date: DateTime.utc(2026, 11, 5).millisecondsSinceEpoch,
        accountId: testAccount.id,
        category: 'Groceries',
        amountPaise: 200,
        note: 'Another small amount',
      ),
    ];
    await pumpApp(tester, historyItems: items, today: today);
    await tester.tap(find.text('Reports').last);
    await pumpUntilFound(tester, find.text('Try Simple view'));
    await tester.tap(find.text('Try Simple view'));

    final categoryRow = find.byKey(
      const ValueKey('simple-category-row-Food & Dining'),
    );
    final reportsScrollable = find
        .descendant(
          of: find.byType(ReportsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      categoryRow,
      240,
      scrollable: reportsScrollable,
    );
    expect(find.text('Expense %'), findsOneWidget);
    final rowAmount = find.byKey(
      const ValueKey('simple-category-amount-Food & Dining'),
    );
    final totalAmount = find.byKey(
      const ValueKey('simple-category-total-amount'),
    );
    final rowRight = tester.getTopRight(rowAmount).dx;
    final totalRight = tester.getTopRight(totalAmount).dx;
    expect((rowRight - totalRight).abs(), lessThan(1));

    final headerAmount = find.byKey(
      const ValueKey('simple-category-header-amount'),
    );
    final headerPercent = find.byKey(
      const ValueKey('simple-category-header-percent'),
    );
    final totalPercent = find.byKey(
      const ValueKey('simple-category-total-percent'),
    );
    expect((tester.getTopRight(headerAmount).dx - rowRight).abs(), lessThan(1));
    expect(
      (tester.getTopRight(headerPercent).dx -
              tester.getTopRight(totalPercent).dx)
          .abs(),
      lessThan(1),
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('History filters by a date range and returns to months', (
    tester,
  ) async {
    await seedExpense('Recent lunch', 15000);
    await seedExpense('Old dinner', 25000, daysAgo: 60);

    await pumpApp(tester, liveHistory: true);
    await openHistory(tester);
    await pumpUntilFound(tester, find.text('Recent lunch'));
    expect(find.text('Monthly overview'), findsOneWidget);
    expect(find.text('Old dinner'), findsNothing);

    await tester.tap(find.text('Filter'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Date range'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Last 3 months'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.ensureVisible(find.text('Apply'));
    await tester.tap(find.text('Apply'));
    await pumpUntilFound(tester, find.text('Old dinner'));

    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('Recent lunch'), findsOneWidget);
    expect(find.byTooltip('Previous month'), findsNothing);
    expect(find.byTooltip('Back to month view'), findsOneWidget);

    await tester.tap(find.byTooltip('Back to month view'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Monthly overview'), findsOneWidget);
    expect(find.text('Old dinner'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Reports tab charts spending and drills into History', (
    tester,
  ) async {
    await seedExpense('Team lunch', 15000);

    await pumpApp(tester, liveHistory: true);
    await tester.tap(find.text('Reports').last);
    await pumpUntilFound(tester, find.text('Include scheduled'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('This month'), findsWidgets);
    expect(find.text('All Accounts'), findsOneWidget);
    expect(find.text('Include scheduled'), findsOneWidget);
    expect(find.text('AVG SPEND / DAY'), findsOneWidget);
    expect(find.text('Cash flow'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Largest expenses'),
      300,
      scrollable: find
          .ancestor(
            of: find.text('Cash flow'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Team lunch'), findsOneWidget);

    // Tapping a category row opens History filtered to it.
    final row = find.text('Food & Dining').first;
    await tester.ensureVisible(row);
    await tester.tap(row);
    await pumpUntilFound(tester, find.widgetWithText(AppBar, 'History'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.widgetWithText(InputChip, 'Food & Dining'), findsOneWidget);
    expect(find.text('Team lunch'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('Backup & Restore replaces the placeholder', (tester) async {
    await pumpApp(tester);
    appRouter.push('/more/backup');
    await pumpUntilFound(tester, find.text('No backup yet'));
    await tester.pumpAndSettle();
    expect(find.text('Save to device'), findsOneWidget);
    expect(find.text('Share backup'), findsOneWidget);
    expect(find.text('Restore from file'), findsOneWidget);

    await tester.tap(find.text('Save to device'));
    await tester.pumpAndSettle();
    expect(find.text('Set a backup password'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'abc');
    await tester.tap(find.text('Create backup'));
    await tester.pumpAndSettle();
    expect(find.text('Use at least 6 characters'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'secret-1');
    await tester.enterText(find.byType(TextFormField).last, 'secret-2');
    await tester.tap(find.text('Create backup'));
    await tester.pumpAndSettle();
    expect(find.text('Passwords do not match'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Set a backup password'), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 30)));
}

Future<void> openCategoryDropdown(WidgetTester tester) async {
  await scrollFormToBottom(tester);
  final dropdown = find.byKey(
    const ValueKey('add-transaction-category-dropdown'),
  );
  await tester.ensureVisible(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
}

Future<void> searchCategoryInMenu(WidgetTester tester, String name) async {
  await tester.enterText(
    find.byKey(const ValueKey('category-dropdown-search')),
    name,
  );
  await tester.pump();
}

Future<void> scrollFormToTop(WidgetTester tester) async {
  final formListView = find.descendant(
    of: find.byType(Form),
    matching: find.byWidgetPredicate(
      (widget) => widget is ListView && widget.scrollDirection == Axis.vertical,
    ),
  );
  final formScrollable = find.descendant(
    of: formListView,
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable &&
          widget.restorationId == null &&
          widget.axisDirection == AxisDirection.down,
    ),
  );
  await tester.drag(formScrollable, const Offset(0, 700));
  await tester.pumpAndSettle();
}

Future<void> scrollFormToBottom(WidgetTester tester) async {
  final formListView = find.descendant(
    of: find.byType(Form),
    matching: find.byWidgetPredicate(
      (widget) => widget is ListView && widget.scrollDirection == Axis.vertical,
    ),
  );
  final formScrollable = find.descendant(
    of: formListView,
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable &&
          widget.restorationId == null &&
          widget.axisDirection == AxisDirection.down,
    ),
  );
  await tester.drag(formScrollable, const Offset(0, -700));
  await tester.pumpAndSettle();
}

class _RecordingTransactionsRepository extends TransactionsRepository {
  _RecordingTransactionsRepository(super.database, {this.completion});

  final Completer<String>? completion;
  int saveCalls = 0;

  String? savedType;
  int? savedAmountPaise;
  String? savedAccountId;
  String? savedCategoryId;
  int? savedTransactionDate;

  @override
  Future<String> createTransaction({
    required String accountId,
    required String categoryId,
    required String type,
    required int amountPaise,
    required int transactionDate,
    String? note,
    String? recurringRuleId,
  }) {
    saveCalls++;
    savedAccountId = accountId;
    savedCategoryId = categoryId;
    savedType = type;
    savedAmountPaise = amountPaise;
    savedTransactionDate = transactionDate;
    return completion?.future ?? Future.value('recorded-transaction');
  }
}
