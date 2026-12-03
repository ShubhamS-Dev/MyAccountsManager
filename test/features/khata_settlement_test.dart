import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_accounts_manager/core/database/app_database.dart';
import 'package:my_accounts_manager/features/export/data/csv_export.dart';
import 'package:my_accounts_manager/features/my_khata/data/khata_messages.dart';
import 'package:my_accounts_manager/features/my_khata/data/khata_repository.dart';

int day(int d) => DateTime.utc(2026, 11, d).millisecondsSinceEpoch;

KhataEntryItem item(
  String id,
  String direction,
  int amount, {
  int entryDay = 1,
  int created = 0,
  int repaid = 0,
  String? note,
}) => KhataEntryItem(
  entry: KhataEntryRow(
    id: id,
    personId: 'p',
    direction: direction,
    amountPaise: amount,
    note: note,
    entryDate: day(entryDay),
    createdAt: created,
    updatedAt: created,
  ),
  personName: 'Test',
  repaidPaise: repaid,
);

void main() {
  group('planKhataSettlement', () {
    // Test ₹100 (oldest) and Testing ₹500 lent, Teshto ₹1,000 borrowed.
    final testCase = [
      item('test', khataLent, 10000, entryDay: 1),
      item('testing', khataLent, 50000, entryDay: 2),
      item('teshto', khataBorrowed, 100000, entryDay: 3),
    ];

    Map<String, (int, int)> byId(KhataSettlementPlan plan) => {
      for (final a in plan.allocations)
        a.item.entry.id: (a.adjustedPaise, a.cashPaise),
    };

    test('adjusts the smaller side and pays the net', () {
      final plan = planKhataSettlement(entries: testCase, paymentDate: day(30));
      expect(plan.receivablePaise, 60000);
      expect(plan.payablePaise, 100000);
      expect(plan.adjustPaise, 60000);
      expect(plan.netPaise, 40000);
      expect(plan.direction, khataBorrowed);
      expect(plan.cashPaise, 40000);
      expect(plan.excessPaise, 0);
      expect(byId(plan), {
        'test': (10000, 0),
        'testing': (50000, 0),
        'teshto': (60000, 40000),
      });
      expect(plan.settledCount, 3);
      expect(plan.settlesAll, isTrue);
      expect(plan.remainingNetPaise, 0);
    });

    test('they pay the net when their side is bigger', () {
      final plan = planKhataSettlement(
        entries: [
          item('a', khataLent, 100000),
          item('b', khataBorrowed, 70000),
        ],
        paymentDate: day(30),
      );
      expect(plan.direction, khataLent);
      expect(plan.adjustPaise, 70000);
      expect(plan.cashPaise, 30000);
      expect(byId(plan), {'a': (70000, 30000), 'b': (70000, 0)});
    });

    test('equal sides only adjust', () {
      final plan = planKhataSettlement(
        entries: [item('a', khataLent, 50000), item('b', khataBorrowed, 50000)],
        paymentDate: day(30),
      );
      expect(plan.direction, isNull);
      expect(plan.netPaise, 0);
      expect(plan.cashPaise, 0);
      expect(plan.ceilingPaise, 0);
      expect(plan.settlesAll, isTrue);
    });

    test('without adjusting, cash settles the bigger side only', () {
      final plan = planKhataSettlement(
        entries: testCase,
        paymentDate: day(30),
        adjust: false,
      );
      // Defaults to the larger side's total; the smaller side stays open.
      expect(plan.adjustPaise, 0);
      expect(plan.ceilingPaise, 100000);
      expect(plan.cashPaise, 100000);
      expect(byId(plan)['teshto'], (0, 100000));
      expect(byId(plan)['test'], (0, 0));
      expect(plan.settledCount, 1);
      expect(plan.remainingNetPaise, 60000);
      expect(plan.settlesAll, isFalse);

      final net = planKhataSettlement(
        entries: testCase,
        paymentDate: day(30),
        adjust: false,
        cashPaise: 40000,
      );
      expect(byId(net)['teshto'], (0, 40000));
      expect(net.settledCount, 0);
    });

    test('part payment leaves the rest open', () {
      final plan = planKhataSettlement(
        entries: testCase,
        paymentDate: day(30),
        cashPaise: 15000,
      );
      final teshto = plan.payable.single;
      expect(teshto.adjustedPaise, 60000);
      expect(teshto.cashPaise, 15000);
      expect(teshto.remainingPaise, 25000);
      expect(plan.settledCount, 2);
      expect(plan.remainingNetPaise, -25000);
    });

    test('only entries dated on or before the payment date count', () {
      final plan = planKhataSettlement(entries: testCase, paymentDate: day(2));
      expect(plan.payablePaise, 0);
      expect(plan.adjustPaise, 0);
      expect(plan.direction, khataLent);
      expect(plan.netPaise, 60000);
      expect(plan.settlesAll, isFalse);
    });

    test('allocates oldest first on both sides', () {
      final plan = planKhataSettlement(
        entries: [
          item('lent-new', khataLent, 30000, entryDay: 4),
          item('lent-old', khataLent, 30000, entryDay: 1),
          item('owe-b', khataBorrowed, 20000, entryDay: 2, created: 2),
          item('owe-a', khataBorrowed, 20000, entryDay: 2, created: 1),
        ],
        paymentDate: day(30),
      );
      expect(plan.receivable.map((a) => a.item.entry.id), [
        'lent-old',
        'lent-new',
      ]);
      expect(plan.payable.map((a) => a.item.entry.id), ['owe-a', 'owe-b']);
      expect(byId(plan), {
        'lent-old': (30000, 0),
        'lent-new': (10000, 20000),
        'owe-a': (20000, 0),
        'owe-b': (20000, 0),
      });
    });

    test('cash above the ceiling becomes excess', () {
      final plan = planKhataSettlement(
        entries: testCase,
        paymentDate: day(30),
        cashPaise: 50000,
      );
      expect(plan.cashPaise, 40000);
      expect(plan.excessPaise, 10000);
    });

    test('ignores settled entries', () {
      final plan = planKhataSettlement(
        entries: [
          item('a', khataLent, 10000, repaid: 10000),
          item('b', khataBorrowed, 30000, repaid: 10000),
        ],
        paymentDate: day(30),
      );
      expect(plan.receivable, isEmpty);
      expect(plan.payablePaise, 20000);
      expect(plan.openCount, 1);
    });
  });

  group('KhataRepository settlements', () {
    late AppDatabase database;
    late KhataRepository khata;
    late String person;
    late String testEntry;
    late String testing;
    late String teshto;

    setUp(() async {
      database = AppDatabase.forTesting(NativeDatabase.memory());
      khata = KhataRepository(database);
      person = await khata.createPerson(name: 'Test');
      testEntry = await khata.createEntry(
        personId: person,
        direction: khataLent,
        amountPaise: 10000,
        entryDate: day(1),
        note: 'Test',
      );
      testing = await khata.createEntry(
        personId: person,
        direction: khataLent,
        amountPaise: 50000,
        entryDate: day(2),
        note: 'Testing',
      );
      teshto = await khata.createEntry(
        personId: person,
        direction: khataBorrowed,
        amountPaise: 100000,
        entryDate: day(3),
        note: 'Teshto',
      );
    });

    tearDown(() async {
      await database.close();
    });

    Future<Map<String, int>> outstanding() async => {
      for (final item in await khata.watchEntries(personId: person).first)
        item.entry.id: item.outstandingPaise,
    };

    Future<KhataPersonSummary> summary() async =>
        (await khata.watchPeopleSummaries().first).single;

    test('settles every entry in one step and undo restores them', () async {
      final before = await outstanding();
      final result = await khata.recordSettlement(
        personId: person,
        paymentDate: day(30),
        note: 'UPI',
      );
      expect(result.adjustedPaise, 60000);
      expect(result.cashPaise, 40000);
      expect(result.direction, khataBorrowed);
      expect(result.settledCount, 3);
      expect(result.excessEntryId, isNull);
      expect(await outstanding(), {testEntry: 0, testing: 0, teshto: 0});
      expect((await summary()).isSettled, isTrue);

      final rows = await database.select(database.khataRepayments).get();
      expect(rows, hasLength(4));
      expect(rows.every((r) => r.settlementId == result.settlementId), isTrue);
      expect(rows.every((r) => r.repaymentDate == day(30)), isTrue);
      final cash = rows.where((r) => r.kind == khataCashKind).single;
      expect(cash.entryId, teshto);
      expect(cash.amountPaise, 40000);
      expect(cash.note, 'UPI');
      final adjustments = rows.where((r) => r.kind == khataAdjustmentKind);
      expect(adjustments.every((r) => r.note == null), isTrue);
      expect(adjustments.fold(0, (sum, r) => sum + r.amountPaise), 120000);

      await khata.undoSettlement(result.settlementId);
      expect(await outstanding(), before);
      expect((await summary()).netPaise, -40000);
      expect(await khata.watchSettlements(person).first, isEmpty);
    });

    test('lists and details settlements', () async {
      final result = await khata.recordSettlement(
        personId: person,
        paymentDate: day(30),
        note: 'UPI',
      );
      final list = await khata.watchSettlements(person).first;
      expect(list, hasLength(1));
      expect(list.single.settlementId, result.settlementId);
      expect(list.single.adjustedPaise, 60000);
      expect(list.single.cashPaise, 40000);
      expect(list.single.cashDirection, khataBorrowed);
      expect(list.single.entryCount, 3);
      expect(list.single.date, day(30));

      final detail = (await khata.watchSettlement(result.settlementId).first)!;
      expect(detail.personName, 'Test');
      expect(detail.note, 'UPI');
      expect(detail.receivable.map((l) => l.item.entry.id), [
        testEntry,
        testing,
      ]);
      expect(detail.receivable.map((l) => l.adjustedPaise), [10000, 50000]);
      expect(detail.payable.single.adjustedPaise, 60000);
      expect(detail.payable.single.cashPaise, 40000);
      expect(detail.excessEntry, isNull);
      expect(await khata.watchSettlement('missing').first, isNull);
    });

    test('part payment leaves Teshto open', () async {
      await khata.recordSettlement(
        personId: person,
        paymentDate: day(30),
        cashPaise: 15000,
      );
      expect(await outstanding(), {testEntry: 0, testing: 0, teshto: 25000});
      expect((await summary()).netPaise, -25000);
    });

    test('rejects excess unless allowed, then books a new entry', () async {
      await expectLater(
        khata.recordSettlement(
          personId: person,
          paymentDate: day(30),
          cashPaise: 50000,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Payment is more than the amount due.',
          ),
        ),
      );
      expect(await database.select(database.khataRepayments).get(), isEmpty);

      final result = await khata.recordSettlement(
        personId: person,
        paymentDate: day(30),
        cashPaise: 50000,
        allowExcess: true,
      );
      expect(result.excessPaise, 10000);
      final extra = (await khata.watchEntry(result.excessEntryId!).first)!;
      expect(extra.entry.direction, khataLent);
      expect(extra.entry.amountPaise, 10000);
      expect(extra.entry.settlementId, result.settlementId);
      expect(extra.entry.note, 'Extra from settlement on 30 Nov 2026');
      final detail = (await khata.watchSettlement(result.settlementId).first)!;
      expect(detail.excessPaise, 10000);
      expect(detail.excessEntry?.entry.id, extra.entry.id);

      await khata.undoSettlement(result.settlementId);
      expect(await khata.watchEntry(extra.entry.id).first, isNull);
      expect((await summary()).netPaise, -40000);
    });

    test('undo is blocked while the extra entry has payments', () async {
      final result = await khata.recordSettlement(
        personId: person,
        paymentDate: day(30),
        cashPaise: 50000,
        allowExcess: true,
      );
      final paymentId = await khata.recordRepayment(
        entryId: result.excessEntryId!,
        amountPaise: 5000,
        repaymentDate: day(30),
      );
      await expectLater(
        khata.undoSettlement(result.settlementId),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Remove the payments on the extra entry first.',
          ),
        ),
      );
      expect(await outstanding(), containsPair(teshto, 0));

      await khata.deleteRepayment(paymentId);
      await khata.undoSettlement(result.settlementId);
      expect(await outstanding(), {
        testEntry: 10000,
        testing: 50000,
        teshto: 100000,
      });
    });

    test('settlement rows cannot be removed one by one', () async {
      final result = await khata.recordSettlement(
        personId: person,
        paymentDate: day(30),
      );
      await expectLater(
        khata.deleteRepayment(result.repaymentIds.first),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'This payment is part of a settlement. Undo the settlement instead.',
          ),
        ),
      );
      await khata.undoSettlement(result.settlementId);
      await khata.recordSettlement(
        personId: person,
        paymentDate: day(30),
        cashPaise: 15000,
      );
      await expectLater(
        khata.deleteEntry(teshto),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Undo the settlement first.',
          ),
        ),
      );
    });

    test('plain repayments keep the existing delete message', () async {
      await khata.recordRepayment(
        entryId: testEntry,
        amountPaise: 1000,
        repaymentDate: day(5),
      );
      await expectLater(
        khata.deleteEntry(testEntry),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Remove the payments first.'),
          ),
        ),
      );
    });

    test('zero-cash settlement when both sides are equal', () async {
      final even = await khata.createPerson(name: 'Even');
      await khata.createEntry(
        personId: even,
        direction: khataLent,
        amountPaise: 50000,
        entryDate: day(1),
      );
      await khata.createEntry(
        personId: even,
        direction: khataBorrowed,
        amountPaise: 50000,
        entryDate: day(2),
      );
      var summaries = await khata.watchPeopleSummaries().first;
      final evenSummary = summaries.firstWhere((s) => s.person.id == even);
      expect(evenSummary.isEvenButOpen, isTrue);
      expect(evenSummary.isSettled, isFalse);

      final result = await khata.recordSettlement(
        personId: even,
        paymentDate: day(30),
      );
      expect(result.cashPaise, 0);
      expect(result.direction, isNull);
      expect(result.repaymentIds, hasLength(2));
      summaries = await khata.watchPeopleSummaries().first;
      final after = summaries.firstWhere((s) => s.person.id == even);
      expect(after.isSettled, isTrue);
      expect(after.isEvenButOpen, isFalse);
    });

    test('validates like recordPayment', () async {
      await expectLater(
        khata.recordSettlement(personId: person, paymentDate: day(1) - 1),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Payment date cannot be before the entry date.',
          ),
        ),
      );
      await khata.recordSettlement(personId: person, paymentDate: day(30));
      await expectLater(
        khata.recordSettlement(personId: person, paymentDate: day(30)),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Nothing is due.',
          ),
        ),
      );
    });

    test('MyKhata totals keep the same net after settling', () async {
      final before = KhataTotals.fromSummaries(
        await khata.watchPeopleSummaries().first,
      );
      await khata.recordSettlement(personId: person, paymentDate: day(30));
      final after = KhataTotals.fromSummaries(
        await khata.watchPeopleSummaries().first,
      );
      expect(before.netPaise, -40000);
      expect(after.netPaise + 40000, 40000);
      expect(after.netPaise, 0);
    });

    test('keeps the note when nothing is paid in cash', () async {
      final even = await khata.createPerson(name: 'Even');
      for (final direction in [khataLent, khataBorrowed]) {
        await khata.createEntry(
          personId: even,
          direction: direction,
          amountPaise: 50000,
          entryDate: day(1),
        );
      }
      final result = await khata.recordSettlement(
        personId: even,
        paymentDate: day(30),
        note: 'Cleared over dinner',
      );
      final detail = (await khata.watchSettlement(result.settlementId).first)!;
      expect(detail.cashPaise, 0);
      expect(detail.note, 'Cleared over dinner');
      final rows = await database.select(database.khataRepayments).get();
      expect(rows.where((r) => r.note != null), hasLength(1));
      final text = KhataMessages.statement(
        name: 'Even',
        entries: await khata.watchEntries(personId: even).first,
        repayments: await khata.activeRepayments(personId: even),
        today: day(30),
      );
      expect(text, contains('Nothing to pay · Cleared over dinner'));
    });

    test('the extra entry changes only by undoing the settlement', () async {
      final result = await khata.recordSettlement(
        personId: person,
        paymentDate: day(30),
        cashPaise: 50000,
        allowExcess: true,
      );
      final extra = result.excessEntryId!;
      Matcher undoFirst() => throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'Undo the settlement first.',
        ),
      );
      await expectLater(khata.deleteEntry(extra), undoFirst());
      await expectLater(
        khata.topUpEntry(entryId: extra, amountPaise: 100),
        undoFirst(),
      );
      await expectLater(
        khata.updateEntry(
          entryId: extra,
          amountPaise: 20000,
          entryDate: day(30),
        ),
        undoFirst(),
      );
      final detail = (await khata.watchSettlement(result.settlementId).first)!;
      expect(detail.excessPaise, 10000);
    });

    test('undo names the later settlement that used the extra entry', () async {
      final first = await khata.recordSettlement(
        personId: person,
        paymentDate: day(30),
        cashPaise: 50000,
        allowExcess: true,
      );
      // The extra entry (they owe you ₹100) is adjusted by a later one.
      await khata.createEntry(
        personId: person,
        direction: khataBorrowed,
        amountPaise: 10000,
        entryDate: day(30),
      );
      await khata.recordSettlement(personId: person, paymentDate: day(30));
      await expectLater(
        khata.undoSettlement(first.settlementId),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Undo the later settlement first.',
          ),
        ),
      );
    });

    test('lines remember whether the settlement cleared the entry', () async {
      final result = await khata.recordSettlement(
        personId: person,
        paymentDate: day(30),
        cashPaise: 35000,
      );
      var detail = (await khata.watchSettlement(result.settlementId).first)!;
      expect(detail.payable.single.dueBeforePaise, 100000);
      expect(detail.payable.single.clearedEntry, isFalse);
      // A later payment settles Teshto; the settlement did not.
      await khata.recordRepayment(
        entryId: teshto,
        amountPaise: 5000,
        repaymentDate: day(30),
      );
      detail = (await khata.watchSettlement(result.settlementId).first)!;
      expect(detail.payable.single.item.isSettled, isTrue);
      expect(detail.payable.single.clearedEntry, isFalse);
      expect(detail.receivable.every((line) => line.clearedEntry), isTrue);
    });

    Matcher stateError(String message) =>
        throwsA(isA<StateError>().having((e) => e.message, 'message', message));

    test('entries in a settlement keep their amount', () async {
      await khata.recordSettlement(
        personId: person,
        paymentDate: day(30),
        cashPaise: 35000,
      );
      // Teshto is still open (₹50 due) but its amount is fixed.
      await expectLater(
        khata.topUpEntry(entryId: teshto, amountPaise: 1000),
        stateError('Undo the settlement first.'),
      );
      await expectLater(
        khata.updateEntry(
          entryId: teshto,
          amountPaise: 110000,
          entryDate: day(3),
        ),
        stateError('Undo the settlement first.'),
      );
      // The note can still change.
      await khata.updateEntry(
        entryId: teshto,
        amountPaise: 100000,
        entryDate: day(3),
        note: 'Rent',
      );
      expect((await outstanding())[teshto], 5000);
    });

    test('entry date cannot move after its first payment', () async {
      await khata.recordRepayment(
        entryId: testing,
        amountPaise: 1000,
        repaymentDate: day(5),
      );
      await expectLater(
        khata.updateEntry(
          entryId: testing,
          amountPaise: 50000,
          entryDate: day(6),
        ),
        stateError('Entry date cannot be after its first payment.'),
      );
      await khata.updateEntry(
        entryId: testing,
        amountPaise: 50000,
        entryDate: day(5),
      );
    });

    test('a settlement with something to pay needs cash', () async {
      await expectLater(
        khata.recordSettlement(
          personId: person,
          paymentDate: day(30),
          cashPaise: 0,
        ),
        stateError('Enter an amount greater than zero.'),
      );
      await expectLater(
        khata.recordSettlement(
          personId: person,
          paymentDate: day(30),
          cashPaise: 0,
          adjust: false,
        ),
        stateError('Enter an amount greater than zero.'),
      );
      expect(await database.select(database.khataRepayments).get(), isEmpty);
    });

    test('CSV marks adjustment rows Adjusted', () async {
      await khata.recordSettlement(personId: person, paymentDate: day(30));
      final csv = CsvExport.khata(
        await khata.watchEntries().first,
        await khata.activeRepayments(),
        day(30),
      );
      final lines = csv.split('\r\n');
      expect(lines.where((l) => l.contains(',Adjusted,')), hasLength(3));
      expect(lines, contains('Repayment,3,2026-11-30,Test,Paid,400.00,,,,'));
    });

    test('statement prints a settlement block and cash lines', () async {
      final other = await khata.createPerson(name: 'Asha');
      final lent = await khata.createEntry(
        personId: other,
        direction: khataLent,
        amountPaise: 20000,
        entryDate: day(1),
      );
      await khata.recordRepayment(
        entryId: lent,
        amountPaise: 5000,
        repaymentDate: day(4),
        note: 'cash',
      );
      final ashaText = KhataMessages.statement(
        name: 'Asha',
        entries: await khata.watchEntries(personId: other).first,
        repayments: await khata.activeRepayments(personId: other),
        today: day(30),
      );
      expect(ashaText, contains('04 Nov 2026  Received ₹50 from Asha · cash'));

      await khata.recordSettlement(personId: person, paymentDate: day(30));
      final text = KhataMessages.statement(
        name: 'Test',
        entries: await khata.watchEntries(personId: person).first,
        repayments: await khata.activeRepayments(personId: person),
        today: day(30),
      );
      expect(
        text,
        contains(
          'Settlement · 30 Nov 2026\n'
          'Adjusted ₹600: Test ₹100, Testing ₹500\n'
          'Against entry total: Teshto ₹1,000\n'
          'You paid ₹400',
        ),
      );
    });

    test('statement labels several entry totals in plural', () async {
      final other = await khata.createPerson(name: 'Asha');
      await khata.createEntry(
        personId: other,
        direction: khataLent,
        amountPaise: 10000,
        entryDate: day(1),
        note: 'Lunch',
      );
      for (final (amount, note) in [(3000, 'Taxi'), (9000, 'Tickets')]) {
        await khata.createEntry(
          personId: other,
          direction: khataBorrowed,
          amountPaise: amount,
          entryDate: day(2),
          note: note,
        );
      }
      await khata.recordSettlement(personId: other, paymentDate: day(30));
      final text = KhataMessages.statement(
        name: 'Asha',
        entries: await khata.watchEntries(personId: other).first,
        repayments: await khata.activeRepayments(personId: other),
        today: day(30),
      );
      expect(
        text,
        contains(
          'Adjusted ₹100: Lunch ₹100\n'
          'Against entry totals: Taxi ₹30, Tickets ₹90\n'
          'You paid ₹20',
        ),
      );
    });
  });
}
