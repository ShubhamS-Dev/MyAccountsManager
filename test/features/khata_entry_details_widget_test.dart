import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:my_accounts_manager/app/app_theme.dart';
import 'package:my_accounts_manager/app/privacy_state.dart';
import 'package:my_accounts_manager/core/database/app_database.dart';
import 'package:my_accounts_manager/core/database/database_provider.dart';
import 'package:my_accounts_manager/core/formatting/date_timestamp.dart';
import 'package:my_accounts_manager/core/platform/external_apps.dart';
import 'package:my_accounts_manager/core/time/today_provider.dart';
import 'package:my_accounts_manager/features/my_khata/data/khata_repository.dart';
import 'package:my_accounts_manager/features/my_khata/presentation/khata_entry_details_page.dart';
import 'package:my_accounts_manager/features/my_khata/presentation/person_details_page.dart';
import 'package:my_accounts_manager/features/my_khata/presentation/record_repayment_page.dart';
import 'package:my_accounts_manager/features/my_khata/presentation/settle_up_page.dart';
import 'package:my_accounts_manager/features/my_khata/presentation/settlement_detail_page.dart';
import 'package:my_accounts_manager/features/settings/settings_providers.dart';

/// UTC date-only value [days] before today, as entries store it.
int daysAgo(int days) {
  final now = DateTime.now().subtract(Duration(days: days));
  return DateOnly.toUtcEpochMilliseconds(
    DateTime(now.year, now.month, now.day),
  );
}

void main() {
  late AppDatabase database;
  late KhataRepository khata;
  late GoRouter router;
  final shared = <String>[];

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    khata = KhataRepository(database);
    shared.clear();
  });

  Future<T> run<T>(WidgetTester tester, Future<T> Function() body) async =>
      (await tester.runAsync(body)) as T;

  /// Test: Test ₹100 (oldest) and Testing ₹500 lent, Teshto ₹1,000 borrowed.
  Future<String> seedTest(WidgetTester tester, {int teshtoDaysAgo = 1}) =>
      run(tester, () async {
        final id = await khata.createPerson(name: 'Test');
        await khata.createEntry(
          personId: id,
          direction: khataLent,
          amountPaise: 10000,
          entryDate: daysAgo(5),
          note: 'Test',
        );
        await khata.createEntry(
          personId: id,
          direction: khataLent,
          amountPaise: 50000,
          entryDate: daysAgo(4),
          note: 'Testing',
        );
        await khata.createEntry(
          personId: id,
          direction: khataBorrowed,
          amountPaise: 100000,
          entryDate: daysAgo(teshtoDaysAgo),
          note: 'Teshto',
        );
        return id;
      });

  Future<void> settle(WidgetTester tester, int frames) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpRouter(
    WidgetTester tester,
    String location, {
    bool hidden = false,
  }) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    addTearDown(database.close);
    router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/khata/people/:personId/settle',
          builder: (context, state) =>
              SettleUpPage(personId: state.pathParameters['personId']!),
        ),
        GoRoute(
          path: '/khata/people/:personId',
          builder: (context, state) =>
              PersonDetailsPage(personId: state.pathParameters['personId']!),
        ),
        GoRoute(
          path: '/khata/settlements/:settlementId',
          builder: (context, state) => SettlementDetailPage(
            settlementId: state.pathParameters['settlementId']!,
          ),
        ),
        GoRoute(
          path: '/khata/people/:personId/repay',
          builder: (context, state) => RecordRepaymentPage.forPerson(
            personId: state.pathParameters['personId']!,
          ),
        ),
        GoRoute(
          path: '/khata/entries/:entryId/repay',
          builder: (context, state) =>
              RecordRepaymentPage(entryId: state.pathParameters['entryId']!),
        ),
        GoRoute(
          path: '/khata/entries/:entryId/edit',
          builder: (context, state) => const Scaffold(body: Text('Edit')),
        ),
        GoRoute(
          path: '/khata/entries/:entryId',
          builder: (context, state) =>
              KhataEntryDetailsPage(entryId: state.pathParameters['entryId']!),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          todayProvider.overrideWithValue(daysAgo(0)),
          themeModeProvider.overrideWith(
            (ref) => Stream.value(ThemeMode.light),
          ),
          storedAmountsHiddenProvider.overrideWith(
            (ref) => Stream.value(hidden),
          ),
          textSharerProvider.overrideWithValue((text, {subject}) async {
            shared.add(text);
          }),
        ],
        child: MaterialApp.router(
          theme: buildAppTheme(brightness: Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await settle(tester, 6);
  }

  /// Live Drift streams leave cleanup timers; unmount inside the test body
  /// so they finish before the binding checks for pending timers.
  void khataWidgetTest(
    String description,
    Future<void> Function(WidgetTester tester) body,
  ) => testWidgets(description, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  Future<String> entryId(WidgetTester tester, String id, String note) =>
      run(tester, () async {
        final items = await khata.watchEntries(personId: id).first;
        return items.singleWhere((item) => item.entry.note == note).entry.id;
      });

  Finder tooltip(String message) => find.byTooltip(message);

  khataWidgetTest('Entry details for an open borrowed entry', (tester) async {
    final id = await seedTest(tester);
    final teshto = await entryId(tester, id, 'Teshto');
    await pumpRouter(tester, '/khata/entries/$teshto');

    expect(find.text('Entry details'), findsOneWidget);
    expect(tooltip('Edit entry'), findsOneWidget);
    expect(tooltip('Delete entry'), findsOneWidget);
    expect(find.text('You owe Test'), findsOneWidget);
    expect(find.text('To give'), findsOneWidget);
    expect(find.text('Paid ₹0'), findsOneWidget);
    expect(find.text('of ₹1,000'), findsOneWidget);
    expect(find.text('Test also owes you ₹600'), findsOneWidget);
    expect(
      find.text('Settle up to adjust it and pay only ₹400.'),
      findsOneWidget,
    );
    expect(find.text('Paid to Test'), findsOneWidget);
    expect(find.text('Add more to this entry'), findsOneWidget);
    expect(find.text('Payments'), findsOneWidget);
    expect(find.text('No payments made yet'), findsOneWidget);
    expect(find.text('Money you pay Test will appear here.'), findsOneWidget);
    expect(find.textContaining('epay'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('khata-entry-settle-hint')));
    await settle(tester, 6);
    expect(find.text('Settle up with Test'), findsOneWidget);
  });

  khataWidgetTest('Entry details for an open lent entry with a payment', (
    tester,
  ) async {
    final id = await seedTest(tester);
    final testing = await entryId(tester, id, 'Testing');
    await run(
      tester,
      () => khata.recordRepayment(
        entryId: testing,
        amountPaise: 20000,
        repaymentDate: daysAgo(1),
      ),
    );
    await pumpRouter(tester, '/khata/entries/$testing');

    expect(find.text('Test owes you'), findsOneWidget);
    expect(find.text('₹300'), findsOneWidget);
    expect(find.text('To get'), findsOneWidget);
    expect(find.text('Received ₹200'), findsOneWidget);
    expect(find.text('You also owe Test ₹1,000'), findsOneWidget);
    expect(find.text('Settle up to adjust it. You pay ₹600.'), findsOneWidget);
    expect(find.text('Received from Test'), findsWidgets);
    expect(find.text('+₹200'), findsOneWidget);
    expect(find.text('Received'), findsOneWidget);
    expect(
      find.text('${DateOnly.format(daysAgo(1))} · Received from Test'),
      findsOneWidget,
    );
    expect(tooltip('Remove payment'), findsOneWidget);
    final delete = tester.widget<IconButton>(
      find.byKey(const ValueKey('khata-entry-delete')),
    );
    expect(delete.onPressed, isNull);
    expect(tooltip('Undo or remove its payments first'), findsOneWidget);
  });

  khataWidgetTest('Entry details after a settlement', (tester) async {
    final id = await seedTest(tester);
    final teshto = await entryId(tester, id, 'Teshto');
    await run(
      tester,
      () => khata.recordSettlement(personId: id, paymentDate: daysAgo(0)),
    );
    await pumpRouter(tester, '/khata/entries/$teshto');
    await settle(tester, 4);
    final today = DateOnly.format(daysAgo(0));

    expect(find.text('Paid in full'), findsOneWidget);
    expect(tooltip('Edit entry'), findsNothing);
    expect(tooltip('Delete entry'), findsNothing);
    expect(find.text('Paid to Test'), findsNothing);
    expect(find.text('₹600'), findsOneWidget);
    expect(find.text('Adjusted'), findsOneWidget);
    expect(
      find.text('$today · Against “Testing” ₹500 and “Test” ₹100'),
      findsOneWidget,
    );
    expect(find.text('−₹400'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('$today · Paid to Test'), findsOneWidget);
    expect(tooltip('Remove payment'), findsNothing);
    expect(
      find.text('Part of a settlement on ${today.substring(0, 6)}'),
      findsOneWidget,
    );
    expect(
      find.text('It also settled 2 other entries with Test.'),
      findsOneWidget,
    );
    expect(
      find.text('Settled entries are locked. Open the settlement to undo it.'),
      findsOneWidget,
    );

    await tester.tap(find.text('−₹400'));
    await settle(tester, 6);
    expect(find.text('Settlement with Test'), findsOneWidget);
  });

  khataWidgetTest('Part-settled entry keeps its amount fixed', (tester) async {
    final id = await seedTest(tester);
    final teshto = await entryId(tester, id, 'Teshto');
    await run(
      tester,
      () => khata.recordSettlement(
        personId: id,
        paymentDate: daysAgo(0),
        cashPaise: 35000,
      ),
    );
    await pumpRouter(tester, '/khata/entries/$teshto');
    await settle(tester, 4);

    // Still open: it can be paid and edited, but not topped up.
    expect(find.text('Paid to Test'), findsOneWidget);
    expect(tooltip('Edit entry'), findsOneWidget);
    expect(find.byKey(const ValueKey('khata-entry-add-more')), findsNothing);
  });

  khataWidgetTest('Extra entry of a settlement cannot be edited or deleted', (
    tester,
  ) async {
    final id = await seedTest(tester);
    final result = await run(
      tester,
      () => khata.recordSettlement(
        personId: id,
        paymentDate: daysAgo(0),
        cashPaise: 50000,
        allowExcess: true,
      ),
    );
    await pumpRouter(tester, '/khata/entries/${result.excessEntryId}');
    expect(find.text('Test owes you'), findsOneWidget);
    expect(tooltip('Edit entry'), findsNothing);
    expect(tooltip('Undo the settlement first'), findsOneWidget);
    final delete = tester.widget<IconButton>(
      find.byKey(const ValueKey('khata-entry-delete')),
    );
    expect(delete.onPressed, isNull);
    expect(find.byKey(const ValueKey('khata-entry-add-more')), findsNothing);
    expect(find.text('Received from Test'), findsOneWidget);
  });

  khataWidgetTest('Entry settled by a plain payment keeps the remove rule', (
    tester,
  ) async {
    final id = await seedTest(tester);
    final test = await entryId(tester, id, 'Test');
    await run(
      tester,
      () => khata.recordRepayment(
        entryId: test,
        amountPaise: 10000,
        repaymentDate: daysAgo(0),
        note: 'Cash',
      ),
    );
    await pumpRouter(tester, '/khata/entries/$test');
    expect(find.text('Received in full'), findsOneWidget);
    expect(find.text('${DateOnly.format(daysAgo(0))} · Cash'), findsOneWidget);
    expect(tooltip('Remove payment'), findsOneWidget);
    expect(
      find.text(
        'Settled entries are locked. Remove the latest payment to reopen.',
      ),
      findsOneWidget,
    );
  });

  khataWidgetTest('Paid to entry shows the hint and the after-saving preview', (
    tester,
  ) async {
    final id = await seedTest(tester);
    final teshto = await entryId(tester, id, 'Teshto');
    await pumpRouter(tester, '/khata/entries/$teshto/repay');

    expect(find.text('Paid to Test'), findsOneWidget);
    expect(find.text('You are paying Test back'), findsOneWidget);
    expect(find.text('₹1,000 to give'), findsOneWidget);
    expect(
      find.text(
        'Test also owes you ₹600. Settle up to adjust it and pay only ₹400.',
      ),
      findsOneWidget,
    );
    expect(find.text('Paid on'), findsOneWidget);
    expect(find.text('Save payment'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('khata-repayment-amount')),
      '400',
    );
    await settle(tester, 2);
    expect(find.text('AFTER SAVING'), findsOneWidget);
    expect(find.text('This entry'), findsOneWidget);
    expect(find.text('₹1,000 → ₹600 to give', findRichText: true), findsOne);
    expect(find.text('Balance with Test'), findsOneWidget);
    expect(find.text("You'll give ₹400 → ₹0", findRichText: true), findsOne);
    expect(
      find.text(
        '₹600 each way would still be open. Use Settle up to clear them '
        'together.',
      ),
      findsOneWidget,
    );
    expect(find.text('Save · Paid ₹400'), findsOneWidget);
  });

  khataWidgetTest('Received from entry and person-level Add payment', (
    tester,
  ) async {
    final id = await seedTest(tester);
    final testing = await entryId(tester, id, 'Testing');
    await pumpRouter(tester, '/khata/entries/$testing/repay');
    expect(find.text('Received from Test'), findsOneWidget);
    expect(find.text('Received on'), findsOneWidget);
    expect(
      find.text(
        'You also owe Test ₹1,000. Settle up to adjust it; you pay ₹400.',
      ),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('khata-repayment-amount')),
      '200',
    );
    await settle(tester, 2);
    expect(find.text('₹500 → ₹300 to get', findRichText: true), findsOne);
    expect(
      find.text("You'll give ₹400 → You'll give ₹600", findRichText: true),
      findsOne,
    );
    expect(find.text('Save · Received ₹200'), findsOneWidget);

    router.go('/khata/people/$id/repay');
    await settle(tester, 12);
    expect(find.text('Add payment'), findsOneWidget);
    expect(find.text('This entry'), findsNothing);
  });

  khataWidgetTest('Add payment hides amounts in the save label', (
    tester,
  ) async {
    final id = await seedTest(tester);
    final teshto = await entryId(tester, id, 'Teshto');
    await pumpRouter(tester, '/khata/entries/$teshto/repay', hidden: true);
    await tester.enterText(
      find.byKey(const ValueKey('khata-repayment-amount')),
      '400',
    );
    await settle(tester, 2);
    expect(find.text('Save · Paid'), findsOneWidget);
    expect(find.textContaining('₹400'), findsNothing);
  });
}
