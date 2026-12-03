import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:my_accounts_manager/app/app_theme.dart';
import 'package:my_accounts_manager/app/app_widgets.dart';
import 'package:my_accounts_manager/app/privacy_state.dart';
import 'package:my_accounts_manager/core/database/app_database.dart';
import 'package:my_accounts_manager/core/database/database_provider.dart';
import 'package:my_accounts_manager/core/formatting/date_timestamp.dart';
import 'package:my_accounts_manager/core/platform/external_apps.dart';
import 'package:my_accounts_manager/core/time/today_provider.dart';
import 'package:my_accounts_manager/features/my_khata/data/khata_repository.dart';
import 'package:my_accounts_manager/features/my_khata/presentation/khata_widgets.dart';
import 'package:my_accounts_manager/features/my_khata/presentation/person_details_page.dart';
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
          path: '/khata/entries/:entryId',
          builder: (context, state) =>
              Scaffold(body: Text('Entry ${state.pathParameters['entryId']}')),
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

  Future<void> openSettleUp(WidgetTester tester, String personId) async {
    await pumpRouter(tester, '/khata/people/$personId');
    router.push('/khata/people/$personId/settle');
    await settle(tester, 6);
  }

  Future<void> tapSave(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('settle-up-save')));
    await settle(tester, 8);
  }

  Future<Map<String, int>> outstanding(WidgetTester tester, String id) =>
      run(tester, () async {
        final items = await khata.watchEntries(personId: id).first;
        return {
          for (final item in items) item.entry.note!: item.outstandingPaise,
        };
      });

  Finder previewRow(String title) => find.descendant(
    of: find.byKey(const ValueKey('settle-up-preview')),
    matching: find.text(title),
  );

  khataWidgetTest('Settle up shows the math, saves, and Undo restores', (
    tester,
  ) async {
    final id = await seedTest(tester);
    await openSettleUp(tester, id);

    expect(find.text('Settle up with Test'), findsOneWidget);
    final math = find.byKey(const ValueKey('settle-up-math'));
    expect(
      find.descendant(of: math, matching: find.text('Test owes you · to get')),
      findsOneWidget,
    );
    expect(find.descendant(of: math, matching: find.text('₹600')), findsOne);
    expect(find.descendant(of: math, matching: find.text('₹1,000')), findsOne);
    expect(
      find.descendant(of: math, matching: find.text('You pay Test')),
      findsOne,
    );
    expect(find.descendant(of: math, matching: find.text('₹400')), findsOne);
    expect(find.text('Adjust the ₹600 Test owes you'), findsOneWidget);
    expect(
      find.text('It is counted against what you owe, so you pay less.'),
      findsOneWidget,
    );
    expect(previewRow('Test · ₹100'), findsOneWidget);
    expect(previewRow('You gave · ₹100 adjusted'), findsOneWidget);
    expect(previewRow('You gave · ₹500 adjusted'), findsOneWidget);
    expect(previewRow('You got · ₹600 adjusted + ₹400 paid'), findsOneWidget);
    expect(previewRow('Settled'), findsNWidgets(3));
    expect(find.text('You pay now'), findsOneWidget);
    expect(find.text('Paid on'), findsOneWidget);
    expect(
      find.text(
        "After saving, Test's balance is ₹0 and 3 entries are marked "
        'Settled. You can undo it.',
      ),
      findsOneWidget,
    );
    expect(find.text('Settle ₹400 · Paid to Test'), findsOneWidget);

    await tapSave(tester);
    expect(find.text('Settled with Test · ₹400 paid'), findsOneWidget);
    expect(await outstanding(tester, id), {
      'Test': 0,
      'Testing': 0,
      'Teshto': 0,
    });
    await settle(tester, 6);
    expect(find.text('ALL SETTLED'), findsOneWidget);
    expect(find.text('Settled today'), findsOneWidget);
    expect(find.text('Paid ₹400 · ₹600 adjusted · 3 entries'), findsOneWidget);
    expect(find.text('Received in full'), findsNWidgets(2));
    expect(find.text('Paid in full'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester, 8);
    expect(await outstanding(tester, id), {
      'Test': 10000,
      'Testing': 50000,
      'Teshto': 100000,
    });
    expect(find.text("YOU'LL GIVE"), findsOneWidget);
  });

  khataWidgetTest('Preview follows the amount, the switch and the date', (
    tester,
  ) async {
    final id = await seedTest(tester, teshtoDaysAgo: 0);
    await openSettleUp(tester, id);

    await tester.enterText(
      find.byKey(const ValueKey('settle-up-amount')),
      '150',
    );
    await settle(tester, 2);
    expect(previewRow('You got · ₹600 adjusted + ₹150 paid'), findsOneWidget);
    expect(previewRow('₹250 to give'), findsOneWidget);
    expect(find.text('Settle ₹150 · Paid to Test'), findsOneWidget);
    expect(
      find.text(
        "After saving, you'll give Test ₹250 and 2 entries are marked "
        'Settled. You can undo it.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('settle-up-adjust')));
    await settle(tester, 2);
    expect(previewRow('You got · ₹150 paid'), findsOneWidget);
    expect(previewRow('₹850 to give'), findsOneWidget);
    expect(previewRow('Test · ₹100'), findsNothing);

    // Teshto is dated today: as of yesterday only the lent entries count.
    await tester.tap(find.text('Yesterday'));
    await settle(tester, 4);
    final math = find.byKey(const ValueKey('settle-up-math'));
    expect(
      find.descendant(of: math, matching: find.text('Test pays you')),
      findsOne,
    );
    expect(find.text('Received on'), findsOneWidget);
    expect(find.textContaining('As of '), findsOneWidget);
    expect(find.text('Adjust the ₹600 Test owes you'), findsNothing);
  });

  khataWidgetTest('Adjust off pays the larger side in full by default', (
    tester,
  ) async {
    final id = await seedTest(tester);
    await openSettleUp(tester, id);
    await tester.tap(find.byKey(const ValueKey('settle-up-adjust')));
    await settle(tester, 4);
    final math = find.byKey(const ValueKey('settle-up-math'));
    expect(
      find.descendant(of: math, matching: find.text('You pay Test')),
      findsOne,
    );
    expect(
      find.descendant(of: math, matching: find.text('₹1,000')),
      findsNWidgets(2),
    );
    expect(previewRow('You got · ₹1,000 paid'), findsOneWidget);
    expect(previewRow('Test · ₹100'), findsNothing);
    expect(find.text('Settle ₹1,000 · Paid to Test'), findsOneWidget);
    expect(
      find.text(
        "After saving, you'll get ₹600 from Test and 1 entry is marked "
        'Settled. You can undo it.',
      ),
      findsOneWidget,
    );
    await tapSave(tester);
    expect(await outstanding(tester, id), {
      'Test': 10000,
      'Testing': 50000,
      'Teshto': 0,
    });
  });

  khataWidgetTest('Equal sides hide the Adjust switch', (tester) async {
    final id = await run(tester, () async {
      final id = await khata.createPerson(name: 'Aman');
      await khata.createEntry(
        personId: id,
        direction: khataLent,
        amountPaise: 30000,
        entryDate: daysAgo(3),
      );
      await khata.createEntry(
        personId: id,
        direction: khataLent,
        amountPaise: 20000,
        entryDate: daysAgo(3),
      );
      await khata.createEntry(
        personId: id,
        direction: khataBorrowed,
        amountPaise: 50000,
        entryDate: daysAgo(2),
      );
      return id;
    });
    await pumpRouter(tester, '/khata/people/$id');
    expect(find.text('3 entries are still open'), findsOneWidget);
    expect(
      find.text(
        'Each side cancels out, but none of them is cleared until you '
        'settle up.',
      ),
      findsOneWidget,
    );
    router.push('/khata/people/$id/settle');
    await settle(tester, 6);
    expect(find.byKey(const ValueKey('settle-up-adjust')), findsNothing);
    await tapSave(tester);
    expect(find.text('Settled with Aman'), findsOneWidget);
  });

  khataWidgetTest('More than you owe asks before booking a new entry', (
    tester,
  ) async {
    final id = await seedTest(tester);
    await openSettleUp(tester, id);
    await tester.enterText(
      find.byKey(const ValueKey('settle-up-amount')),
      '500',
    );
    await settle(tester, 2);
    await tapSave(tester);

    expect(find.text('More than you owe'), findsOneWidget);
    expect(
      find.text(
        'After adjusting ₹600, you owe Test ₹400. The extra ₹100 will be '
        'saved as a new entry: Test owes you ₹100.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Back to edit'));
    await settle(tester, 4);
    expect(find.text('Settle up with Test'), findsOneWidget);
    expect(await outstanding(tester, id), containsPair('Teshto', 100000));

    await tapSave(tester);
    await tester.tap(find.text('Settle with new entry of ₹100'));
    await settle(tester, 8);
    expect(find.text('Settled, extra saved as a new entry'), findsOneWidget);
    final entries = await run(
      tester,
      () => khata.watchEntries(personId: id).first,
    );
    final extra = entries.singleWhere(
      (item) => item.entry.settlementId != null,
    );
    expect(extra.isLent, isTrue);
    expect(extra.outstandingPaise, 10000);
  });

  khataWidgetTest('Even but open person settles with nothing to pay', (
    tester,
  ) async {
    final id = await run(tester, () async {
      final id = await khata.createPerson(name: 'Aman');
      await khata.createEntry(
        personId: id,
        direction: khataLent,
        amountPaise: 50000,
        entryDate: daysAgo(3),
        note: 'Lunch',
      );
      await khata.createEntry(
        personId: id,
        direction: khataBorrowed,
        amountPaise: 50000,
        entryDate: daysAgo(2),
        note: 'Movie tickets',
      );
      return id;
    });
    await pumpRouter(tester, '/khata/people/$id');
    expect(find.text('EVEN · NOT SETTLED YET'), findsOneWidget);
    expect(find.text('ALL SETTLED'), findsNothing);
    expect(find.text('2 entries are still open'), findsOneWidget);
    expect(
      find.text(
        'Each side cancels out, but neither entry is cleared until you '
        'settle up.',
      ),
      findsOneWidget,
    );
    expect(find.text('Settle up · nothing to pay'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('person-details-settle-up')));
    await settle(tester, 6);
    expect(find.text('Nothing to pay'), findsOneWidget);
    expect(find.byKey(const ValueKey('settle-up-amount')), findsNothing);
    await tapSave(tester);
    expect(find.text('Settled with Aman'), findsOneWidget);
    await settle(tester, 4);
    expect(find.text('ALL SETTLED'), findsOneWidget);
  });

  khataWidgetTest('Hidden amounts keep amounts out of Settle up', (
    tester,
  ) async {
    final id = await seedTest(tester);
    await pumpRouter(tester, '/khata/people/$id', hidden: true);
    router.push('/khata/people/$id/settle');
    await settle(tester, 6);
    expect(find.text('Settle full amount · Paid to Test'), findsOneWidget);
    expect(find.textContaining('₹400'), findsNothing);
    expect(find.text('Adjust the $hiddenAmountMask Test owes you'), findsOne);
    // The amount field is not pre-filled with the net while hidden.
    final field = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey('settle-up-amount')),
        matching: find.byType(TextField),
      ),
    );
    expect(field.controller!.text, isEmpty);
    expect(find.text('400'), findsNothing);
    expect(find.text('Leave empty to settle full amount'), findsOneWidget);
    // A typed amount drops the full-amount label; clearing brings it back.
    final amount = find.descendant(
      of: find.byKey(const ValueKey('settle-up-amount')),
      matching: find.byType(TextField),
    );
    await tester.enterText(amount, '100');
    await settle(tester, 2);
    expect(find.text('Settle · Paid to Test'), findsOneWidget);
    await tester.enterText(amount, '');
    await settle(tester, 2);
    expect(find.text('Settle full amount · Paid to Test'), findsOneWidget);
    await tapSave(tester);
    expect(find.text('Settled with Test'), findsOneWidget);
    // An untouched empty field pays the full amount.
    expect(await outstanding(tester, id), {
      'Test': 0,
      'Testing': 0,
      'Teshto': 0,
    });
  });

  khataWidgetTest('Settlement detail explains and undoes the settlement', (
    tester,
  ) async {
    final id = await seedTest(tester);
    final result = await run(
      tester,
      () => khata.recordSettlement(
        personId: id,
        paymentDate: daysAgo(0),
        note: 'UPI',
      ),
    );
    await pumpRouter(tester, '/khata/people/$id');
    await tester.tap(
      find.byKey(const ValueKey('person-details-settlements-chip')),
    );
    await settle(tester, 2);
    expect(find.text('Settled ${DateOnly.format(daysAgo(0))}'), findsOneWidget);
    expect(find.text('Adjusted ₹600 · Paid ₹400 · 3 entries'), findsOneWidget);
    await tester.tap(find.text('Settled ${DateOnly.format(daysAgo(0))}'));
    await settle(tester, 6);

    expect(find.text('Settlement with Test'), findsOneWidget);
    expect(
      find.text('${DateOnly.format(daysAgo(0))} · UPI'.toUpperCase()),
      findsOneWidget,
    );
    expect(find.text('Test owed you · 2 entries'), findsOneWidget);
    expect(find.text('You owed Test · 1 entry'), findsOneWidget);
    expect(find.text('Paid to Test'), findsOneWidget);
    expect(find.text('TEST OWED YOU · ₹600 ADJUSTED'), findsOneWidget);
    expect(find.text('YOU OWED TEST · ₹1,000 CLEARED'), findsOneWidget);
    expect(find.text('Adjusted'), findsNWidgets(2));
    expect(find.text('₹600 adjusted + ₹400 paid'), findsOneWidget);
    expect(
      find.text(
        'The ₹600 Test owed you was cancelled against ₹600 of the ₹1,000 '
        'you owed on “Teshto”. You paid the remaining ₹400.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Undo reopens all 3 entries and removes the ₹400 payment record.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('settlement-undo')));
    await settle(tester, 4);
    await tester.tap(find.widgetWithText(FilledButton, 'Undo settlement'));
    await settle(tester, 8);
    expect(await outstanding(tester, id), {
      'Test': 10000,
      'Testing': 50000,
      'Teshto': 100000,
    });
    expect(
      await run(tester, () => khata.watchSettlement(result.settlementId).first),
      isNull,
    );
    expect(find.text("YOU'LL GIVE"), findsOneWidget);
  });

  khataWidgetTest('Missing settlement shows not found', (tester) async {
    await pumpRouter(tester, '/khata/settlements/missing');
    expect(find.text('Settlement not found'), findsOneWidget);
  });

  khataWidgetTest('Person Details actions follow what is open', (tester) async {
    // Both sides open, net you give: Settle up leads; no reminder.
    final id = await seedTest(tester);
    await pumpRouter(tester, '/khata/people/$id');
    expect(find.text("YOU'LL GIVE"), findsOneWidget);
    expect(find.text('Owes you ₹600 · You owe ₹1,000'), findsOneWidget);
    expect(find.text('Settle up ₹400'), findsOneWidget);
    expect(
      find.text('Adjusts ₹600 each way, then you pay the ₹400 difference.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(OutlinedButton, 'Add payment'), findsOneWidget);
    expect(find.text('Send reminder'), findsNothing);
    expect(find.text('To get'), findsNWidgets(2));
    expect(find.text('To give'), findsOneWidget);
    expect(find.text('Ledger'), findsOneWidget);
  });

  khataWidgetTest('Net you get shows the reminder with the net amount', (
    tester,
  ) async {
    final id = await run(tester, () async {
      final id = await khata.createPerson(name: 'Ravi');
      await khata.createEntry(
        personId: id,
        direction: khataLent,
        amountPaise: 100000,
        entryDate: daysAgo(3),
      );
      final borrowed = await khata.createEntry(
        personId: id,
        direction: khataBorrowed,
        amountPaise: 80000,
        entryDate: daysAgo(2),
      );
      await khata.recordRepayment(
        entryId: borrowed,
        amountPaise: 10000,
        repaymentDate: daysAgo(1),
      );
      return id;
    });
    await pumpRouter(tester, '/khata/people/$id');
    expect(find.text("YOU'LL GET"), findsOneWidget);
    expect(
      find.text(
        'Adjusts ₹700 each way, then Ravi pays you the ₹300 difference.',
      ),
      findsOneWidget,
    );
    expect(find.text('₹700 to give'), findsOneWidget);
    await tester.tap(find.text('Send reminder'));
    await settle(tester, 2);
    expect(shared.single, contains('₹300 is pending'));
  });

  khataWidgetTest(
    'Only one side open keeps Add payment as the primary action',
    (tester) async {
      final id = await run(tester, () async {
        final id = await khata.createPerson(name: 'Asha');
        await khata.createEntry(
          personId: id,
          direction: khataLent,
          amountPaise: 20000,
          entryDate: daysAgo(3),
        );
        return id;
      });
      await pumpRouter(tester, '/khata/people/$id');
      expect(
        find.byKey(const ValueKey('person-details-settle-up')),
        findsNothing,
      );
      expect(find.widgetWithText(PrimaryButton, 'Add payment'), findsOneWidget);
      expect(find.text('Send reminder'), findsOneWidget);
    },
  );

  testWidgets('People list marks even but open people', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(brightness: Brightness.light),
        home: const Scaffold(
          body: Column(
            children: [
              NetPositionLabel(netPaise: 0, hidden: false, evenButOpen: true),
              NetPositionLabel(netPaise: 0, hidden: false),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Even · not settled'), findsOneWidget);
    expect(find.text('Settled'), findsOneWidget);
    await database.close();
  });
}
