import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/formatting/date_timestamp.dart';

const khataLent = 'lent';
const khataBorrowed = 'borrowed';

/// [KhataRepaymentRow.kind] values. Null in older rows means cash.
const khataCashKind = 'cash';
const khataAdjustmentKind = 'adjustment';

/// Largest amount accepted by money inputs: 12 whole-rupee digits.
const khataMaxAmountPaise = 99999999999999;

class KhataPersonSummary {
  const KhataPersonSummary({
    required this.person,
    required this.receivablePaise,
    required this.payablePaise,
    required this.openEntries,
    required this.totalEntries,
    this.lastEntryDate,
  });

  final KhataPersonRow person;

  /// Outstanding amount this person owes you.
  final int receivablePaise;

  /// Outstanding amount you owe this person.
  final int payablePaise;
  final int openEntries;
  final int totalEntries;
  final int? lastEntryDate;

  /// Positive: you will get money. Negative: you will give money.
  int get netPaise => receivablePaise - payablePaise;
  bool get isSettled => openEntries == 0;

  /// Both sides cancel out but entries are still open: not settled yet.
  bool get isEvenButOpen => netPaise == 0 && !isSettled;
}

class KhataEntryItem {
  const KhataEntryItem({
    required this.entry,
    required this.personName,
    required this.repaidPaise,
  });

  final KhataEntryRow entry;
  final String personName;
  final int repaidPaise;

  int get outstandingPaise => entry.amountPaise - repaidPaise;
  bool get isSettled => outstandingPaise <= 0;
  bool get isLent => entry.direction == khataLent;
}

class KhataTotals {
  const KhataTotals({
    required this.receivablePaise,
    required this.payablePaise,
    required this.people,
    required this.openPeople,
  });

  final int receivablePaise;
  final int payablePaise;
  final int people;
  final int openPeople;

  int get netPaise => receivablePaise - payablePaise;

  static KhataTotals fromSummaries(List<KhataPersonSummary> summaries) {
    var receivable = 0;
    var payable = 0;
    var open = 0;
    for (final summary in summaries) {
      receivable += summary.receivablePaise;
      payable += summary.payablePaise;
      if (!summary.isSettled) open++;
    }
    return KhataTotals(
      receivablePaise: receivable,
      payablePaise: payable,
      people: summaries.length,
      openPeople: open,
    );
  }
}

/// How one payment splits across a person's open entries.
class KhataPaymentPlan {
  const KhataPaymentPlan({
    required this.allocations,
    required this.excessPaise,
  });

  /// Entry id to the amount applied to it, oldest entry first.
  final List<({KhataEntryItem item, int paise})> allocations;

  /// Amount left after every eligible entry is settled.
  final int excessPaise;

  int get appliedPaise =>
      allocations.fold(0, (sum, allocation) => sum + allocation.paise);
  int get settledCount => allocations
      .where(
        (allocation) => allocation.paise == allocation.item.outstandingPaise,
      )
      .length;
}

/// Splits [amountPaise] across [entries] oldest first. Only open entries in
/// [direction] dated on or before [paymentDate] are eligible, because a
/// repayment cannot predate its entry.
KhataPaymentPlan planKhataPayment({
  required List<KhataEntryItem> entries,
  required String direction,
  required int amountPaise,
  required int paymentDate,
}) {
  final eligible =
      entries
          .where(
            (item) =>
                !item.isSettled &&
                item.entry.direction == direction &&
                item.entry.entryDate <= paymentDate,
          )
          .toList()
        ..sort((a, b) {
          final byDate = a.entry.entryDate.compareTo(b.entry.entryDate);
          return byDate != 0
              ? byDate
              : a.entry.createdAt.compareTo(b.entry.createdAt);
        });
  var remaining = amountPaise;
  final allocations = <({KhataEntryItem item, int paise})>[];
  for (final item in eligible) {
    if (remaining <= 0) break;
    final applied = remaining < item.outstandingPaise
        ? remaining
        : item.outstandingPaise;
    allocations.add((item: item, paise: applied));
    remaining -= applied;
  }
  return KhataPaymentPlan(allocations: allocations, excessPaise: remaining);
}

/// Rows written by one payment, so the whole payment can be undone.
class KhataPaymentResult {
  const KhataPaymentResult({
    required this.repaymentIds,
    required this.settledCount,
    this.excessEntryId,
    this.excessPaise = 0,
  });

  final List<String> repaymentIds;
  final int settledCount;
  final String? excessEntryId;
  final int excessPaise;
}

String khataOppositeDirection(String direction) =>
    direction == khataLent ? khataBorrowed : khataLent;

/// What one settlement does to one entry.
class KhataSettlementAllocation {
  const KhataSettlementAllocation({
    required this.item,
    required this.adjustedPaise,
    required this.cashPaise,
  });

  final KhataEntryItem item;

  /// Cancelled against entries in the other direction.
  final int adjustedPaise;

  /// Paid or received in cash.
  final int cashPaise;

  int get appliedPaise => adjustedPaise + cashPaise;

  /// Still due on the entry after the settlement.
  int get remainingPaise => item.outstandingPaise - appliedPaise;
  bool get settles => remainingPaise <= 0;
}

/// How one settlement splits across a person's open entries in both
/// directions. See [planKhataSettlement].
class KhataSettlementPlan {
  const KhataSettlementPlan({
    required this.receivable,
    required this.payable,
    required this.receivablePaise,
    required this.payablePaise,
    required this.adjustPaise,
    required this.cashPaise,
    required this.excessPaise,
    required this.direction,
    required this.openCount,
  });

  /// Allocations on entries this person owes you, oldest first. Every
  /// eligible entry is listed, including ones the settlement does not touch.
  final List<KhataSettlementAllocation> receivable;

  /// Allocations on entries you owe this person, oldest first.
  final List<KhataSettlementAllocation> payable;

  /// Outstanding totals of the eligible entries on each side.
  final int receivablePaise;
  final int payablePaise;

  /// Amount cancelled on each side.
  final int adjustPaise;

  /// Cash applied to entries, excluding [excessPaise].
  final int cashPaise;

  /// Cash above what is due; booked as a new entry in the opposite direction.
  final int excessPaise;

  /// Side the cash settles: `borrowed` (you pay), `lent` (they pay), or null
  /// when both sides are equal.
  final String? direction;

  /// Every open entry passed in, including ones dated after the payment.
  final int openCount;

  /// Difference between the two sides, always positive or zero.
  int get netPaise => (receivablePaise - payablePaise).abs();

  /// Most cash the entries can take before the rest becomes [excessPaise].
  int get ceilingPaise => adjustPaise > 0
      ? netPaise
      : direction == khataLent
      ? receivablePaise
      : direction == khataBorrowed
      ? payablePaise
      : 0;

  List<KhataSettlementAllocation> get allocations => [
    ...receivable,
    ...payable,
  ];

  /// Entries the settlement changes.
  List<KhataSettlementAllocation> get affected => [
    for (final allocation in allocations)
      if (allocation.appliedPaise > 0) allocation,
  ];

  int get settledCount =>
      affected.where((allocation) => allocation.settles).length;

  /// True when no open entry is left after the settlement.
  bool get settlesAll => settledCount == openCount;

  /// Net still open after the settlement. Positive: they owe you.
  int get remainingNetPaise {
    var net = 0;
    for (final allocation in receivable) {
      net += allocation.remainingPaise;
    }
    for (final allocation in payable) {
      net -= allocation.remainingPaise;
    }
    return net;
  }
}

/// Plans a settlement: when [adjust] is set, the smaller side total is
/// cancelled against the other side, oldest entries first on both sides;
/// [cashPaise] then settles the larger side oldest first. It defaults to
/// what that side can take: the net when adjusting, otherwise the larger
/// side's total.
/// Only open entries dated on or before [paymentDate] are eligible.
KhataSettlementPlan planKhataSettlement({
  required List<KhataEntryItem> entries,
  required int paymentDate,
  int? cashPaise,
  bool adjust = true,
}) {
  int byAge(KhataEntryItem a, KhataEntryItem b) {
    final byDate = a.entry.entryDate.compareTo(b.entry.entryDate);
    return byDate != 0
        ? byDate
        : a.entry.createdAt.compareTo(b.entry.createdAt);
  }

  final open = entries.where((item) => !item.isSettled).toList();
  final eligible =
      open.where((item) => item.entry.entryDate <= paymentDate).toList()
        ..sort(byAge);
  final receivableItems = eligible.where((item) => item.isLent).toList();
  final payableItems = eligible.where((item) => !item.isLent).toList();
  int total(List<KhataEntryItem> items) =>
      items.fold(0, (sum, item) => sum + item.outstandingPaise);
  final receivablePaise = total(receivableItems);
  final payablePaise = total(payableItems);
  final adjustPaise = adjust
      ? (receivablePaise < payablePaise ? receivablePaise : payablePaise)
      : 0;
  final direction = receivablePaise == payablePaise
      ? null
      : payablePaise > receivablePaise
      ? khataBorrowed
      : khataLent;
  final net = (receivablePaise - payablePaise).abs();

  List<int> spread(List<KhataEntryItem> items, int amount, [List<int>? used]) {
    var remaining = amount;
    return [
      for (final (index, item) in items.indexed)
        () {
          final room = item.outstandingPaise - (used?[index] ?? 0);
          final applied = remaining < room ? remaining : room;
          remaining -= applied;
          return applied;
        }(),
    ];
  }

  final receivableAdjusted = spread(receivableItems, adjustPaise);
  final payableAdjusted = spread(payableItems, adjustPaise);
  final ceiling = adjust
      ? net
      : direction == khataLent
      ? receivablePaise
      : direction == khataBorrowed
      ? payablePaise
      : 0;
  final cash = cashPaise ?? ceiling;
  final applied = cash < ceiling ? cash : ceiling;
  final excess = cash - applied;
  final receivableCash = direction == khataLent
      ? spread(receivableItems, applied, receivableAdjusted)
      : List.filled(receivableItems.length, 0);
  final payableCash = direction == khataBorrowed
      ? spread(payableItems, applied, payableAdjusted)
      : List.filled(payableItems.length, 0);

  List<KhataSettlementAllocation> zip(
    List<KhataEntryItem> items,
    List<int> adjusted,
    List<int> paid,
  ) => [
    for (final (index, item) in items.indexed)
      KhataSettlementAllocation(
        item: item,
        adjustedPaise: adjusted[index],
        cashPaise: paid[index],
      ),
  ];

  return KhataSettlementPlan(
    receivable: zip(receivableItems, receivableAdjusted, receivableCash),
    payable: zip(payableItems, payableAdjusted, payableCash),
    receivablePaise: receivablePaise,
    payablePaise: payablePaise,
    adjustPaise: adjustPaise,
    cashPaise: applied,
    excessPaise: excess,
    direction: direction,
    openCount: open.length,
  );
}

/// Rows written by one settlement. Undo with
/// [KhataRepository.undoSettlement].
class KhataSettlementResult {
  const KhataSettlementResult({
    required this.settlementId,
    required this.repaymentIds,
    required this.settledCount,
    required this.adjustedPaise,
    required this.cashPaise,
    required this.direction,
    this.excessEntryId,
    this.excessPaise = 0,
  });

  final String settlementId;
  final List<String> repaymentIds;
  final int settledCount;

  /// Amount cancelled on each side.
  final int adjustedPaise;

  /// Cash applied to entries, excluding [excessPaise].
  final int cashPaise;

  /// Side the cash settled (`borrowed`: you paid), or null for no cash.
  final String? direction;
  final String? excessEntryId;
  final int excessPaise;
}

/// One entry's part in a saved settlement.
class KhataSettlementLine {
  const KhataSettlementLine({
    required this.item,
    required this.adjustedPaise,
    required this.cashPaise,
    required this.dueBeforePaise,
  });

  final KhataEntryItem item;
  final int adjustedPaise;
  final int cashPaise;

  /// What was due on the entry just before this settlement.
  final int dueBeforePaise;

  int get appliedPaise => adjustedPaise + cashPaise;

  /// The settlement itself cleared the entry, whatever happened later.
  bool get clearedEntry => appliedPaise >= dueBeforePaise;
}

/// A saved settlement as listed on Person Details.
class KhataSettlementSummary {
  const KhataSettlementSummary({
    required this.settlementId,
    required this.personId,
    required this.personName,
    required this.date,
    required this.createdAt,
    required this.adjustedPaise,
    required this.cashPaise,
    required this.cashDirection,
    required this.entryCount,
    required this.excessPaise,
  });

  final String settlementId;
  final String personId;
  final String personName;
  final int date;
  final int createdAt;

  /// Amount cancelled on each side.
  final int adjustedPaise;
  final int cashPaise;

  /// `borrowed` when you paid, `lent` when they paid, null when no cash.
  final String? cashDirection;
  final int entryCount;
  final int excessPaise;
}

/// A saved settlement with every entry it touched.
class KhataSettlementDetail extends KhataSettlementSummary {
  const KhataSettlementDetail({
    required super.settlementId,
    required super.personId,
    required super.personName,
    required super.date,
    required super.createdAt,
    required super.adjustedPaise,
    required super.cashPaise,
    required super.cashDirection,
    required super.entryCount,
    required super.excessPaise,
    required this.receivable,
    required this.payable,
    required this.note,
    required this.excessEntry,
  });

  /// Entries this person owed you, oldest first.
  final List<KhataSettlementLine> receivable;

  /// Entries you owed this person, oldest first.
  final List<KhataSettlementLine> payable;

  /// Note saved with the cash part.
  final String? note;

  /// Entry created for an amount above what was due.
  final KhataEntryItem? excessEntry;

  List<KhataSettlementLine> get lines => [...receivable, ...payable];
}

/// Independent MyKhata ledger. Never reads or writes Account tables.
class KhataRepository {
  KhataRepository(this._database);

  final AppDatabase _database;
  static const _uuid = Uuid();

  static const _repaidSubquery = '''
    LEFT JOIN (
      SELECT entry_id, SUM(amount_paise) AS repaid
      FROM khata_repayments
      WHERE deleted_at IS NULL
      GROUP BY entry_id
    ) r ON r.entry_id = e.id
  ''';

  Stream<List<KhataPersonSummary>> watchPeopleSummaries() {
    return _database
        .customSelect(
          '''
      SELECT p.*,
        COALESCE(SUM(CASE WHEN e.direction = 'lent'
          THEN e.amount_paise - COALESCE(r.repaid, 0) END), 0) AS receivable,
        COALESCE(SUM(CASE WHEN e.direction = 'borrowed'
          THEN e.amount_paise - COALESCE(r.repaid, 0) END), 0) AS payable,
        COUNT(CASE WHEN e.amount_paise > COALESCE(r.repaid, 0)
          THEN 1 END) AS open_entries,
        COUNT(e.id) AS total_entries,
        MAX(e.entry_date) AS last_entry_date
      FROM khata_people p
      LEFT JOIN khata_entries e
        ON e.person_id = p.id AND e.deleted_at IS NULL
      $_repaidSubquery
      GROUP BY p.id
      ORDER BY p.name COLLATE NOCASE
      ''',
          readsFrom: {
            _database.khataPeople,
            _database.khataEntries,
            _database.khataRepayments,
          },
        )
        .watch()
        .map(
          (rows) => [
            for (final row in rows)
              KhataPersonSummary(
                person: _database.khataPeople.map(row.data),
                receivablePaise: row.read<int>('receivable'),
                payablePaise: row.read<int>('payable'),
                openEntries: row.read<int>('open_entries'),
                totalEntries: row.read<int>('total_entries'),
                lastEntryDate: row.readNullable<int>('last_entry_date'),
              ),
          ],
        );
  }

  Stream<List<KhataEntryItem>> watchEntries({String? personId}) =>
      _entriesQuery(
        personId,
      ).watch().map((rows) => rows.map(_entryItem).toList());

  Selectable<QueryRow> _entriesQuery(String? personId) {
    return _database.customSelect(
      '''
      SELECT e.*, p.name AS person_name, COALESCE(r.repaid, 0) AS repaid
      FROM khata_entries e
      INNER JOIN khata_people p ON p.id = e.person_id
      $_repaidSubquery
      WHERE e.deleted_at IS NULL
        ${personId == null ? '' : 'AND e.person_id = ?'}
      ORDER BY e.entry_date DESC, e.created_at DESC
      ''',
      variables: [if (personId != null) Variable.withString(personId)],
      readsFrom: {
        _database.khataPeople,
        _database.khataEntries,
        _database.khataRepayments,
      },
    );
  }

  Stream<KhataEntryItem?> watchEntry(String entryId) {
    return _database
        .customSelect(
          '''
      SELECT e.*, p.name AS person_name, COALESCE(r.repaid, 0) AS repaid
      FROM khata_entries e
      INNER JOIN khata_people p ON p.id = e.person_id
      $_repaidSubquery
      WHERE e.id = ? AND e.deleted_at IS NULL
      ''',
          variables: [Variable.withString(entryId)],
          readsFrom: {
            _database.khataPeople,
            _database.khataEntries,
            _database.khataRepayments,
          },
        )
        .watch()
        .map((rows) => rows.isEmpty ? null : _entryItem(rows.single));
  }

  Stream<KhataPersonRow?> watchPerson(String personId) {
    return (_database.select(
      _database.khataPeople,
    )..where((row) => row.id.equals(personId))).watchSingleOrNull();
  }

  Stream<List<KhataRepaymentRow>> watchRepayments(String entryId) {
    return (_database.select(_database.khataRepayments)
          ..where((row) => row.entryId.equals(entryId))
          ..where((row) => row.deletedAt.isNull())
          ..orderBy([
            (row) => OrderingTerm.desc(row.repaymentDate),
            (row) => OrderingTerm.desc(row.createdAt),
          ]))
        .watch();
  }

  KhataEntryItem _entryItem(QueryRow row) => KhataEntryItem(
    entry: _database.khataEntries.map(row.data),
    personName: row.read<String>('person_name'),
    repaidPaise: row.read<int>('repaid'),
  );

  Future<String> createPerson({
    required String name,
    String? phone,
    String? note,
    int? colorValue,
  }) async {
    final normalizedName = _requireName(name);
    final now = _now();
    final id = _uuid.v4();
    await _database
        .into(_database.khataPeople)
        .insert(
          KhataPeopleCompanion.insert(
            id: id,
            name: normalizedName,
            phone: Value(_optional(phone)),
            note: Value(_optional(note)),
            colorValue: Value(colorValue),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  Future<void> updatePerson({
    required String personId,
    required String name,
    String? phone,
    String? note,
    int? colorValue,
  }) async {
    final normalizedName = _requireName(name);
    final changed =
        await (_database.update(
          _database.khataPeople,
        )..where((row) => row.id.equals(personId))).write(
          KhataPeopleCompanion(
            name: Value(normalizedName),
            phone: Value(_optional(phone)),
            note: Value(_optional(note)),
            colorValue: Value(colorValue),
            updatedAt: Value(_now()),
          ),
        );
    if (changed == 0) throw StateError('Person not found.');
  }

  /// Deletes a person only when they have no active ledger entries.
  ///
  /// Entries the user already deleted (and their repayments) are purged with
  /// the person, because they can no longer be shown without them.
  Future<void> deletePerson(String personId) {
    return _database.transaction(() async {
      final active =
          await (_database.select(_database.khataEntries)
                ..where(
                  (row) =>
                      row.personId.equals(personId) & row.deletedAt.isNull(),
                )
                ..limit(1))
              .get();
      if (active.isNotEmpty) {
        throw StateError(
          'This person has ledger entries and cannot be removed.',
        );
      }
      final deletedEntryIds = _database.selectOnly(_database.khataEntries)
        ..addColumns([_database.khataEntries.id])
        ..where(_database.khataEntries.personId.equals(personId));
      await (_database.delete(
        _database.khataRepayments,
      )..where((row) => row.entryId.isInQuery(deletedEntryIds))).go();
      await (_database.delete(
        _database.khataEntries,
      )..where((row) => row.personId.equals(personId))).go();
      await (_database.delete(
        _database.khataPeople,
      )..where((row) => row.id.equals(personId))).go();
    });
  }

  Future<String> createEntry({
    required String personId,
    required String direction,
    required int amountPaise,
    required int entryDate,
    int? dueDate,
    String? note,
  }) {
    _requireDirection(direction);
    _requireAmount(amountPaise);
    _requireDueDate(entryDate, dueDate);
    return _database.transaction(() async {
      final person = await (_database.select(
        _database.khataPeople,
      )..where((row) => row.id.equals(personId))).getSingleOrNull();
      if (person == null) throw StateError('Select a person first.');
      final now = _now();
      final id = _uuid.v4();
      await _database
          .into(_database.khataEntries)
          .insert(
            KhataEntriesCompanion.insert(
              id: id,
              personId: personId,
              direction: direction,
              amountPaise: amountPaise,
              note: Value(_optionalNote(note)),
              entryDate: entryDate,
              dueDate: Value(dueDate),
              createdAt: now,
              updatedAt: now,
            ),
          );
      return id;
    });
  }

  /// Updates editable entry fields. The amount cannot drop below what has
  /// already been repaid, and settled entries stay settled.
  Future<void> updateEntry({
    required String entryId,
    required int amountPaise,
    required int entryDate,
    int? dueDate,
    String? note,
  }) {
    _requireAmount(amountPaise);
    _requireDueDate(entryDate, dueDate);
    return _database.transaction(() async {
      final current = await _requireActiveEntry(entryId);
      _requireNotFromSettlement(current);
      final repaid = await _repaidPaise(entryId);
      if (repaid >= current.amountPaise) {
        throw StateError('Settled entries cannot be edited.');
      }
      if (amountPaise != current.amountPaise && await _inSettlement(entryId)) {
        throw StateError('Undo the settlement first.');
      }
      final firstPayment = await _firstPaymentDate(entryId);
      if (firstPayment != null && entryDate > firstPayment) {
        throw StateError('Entry date cannot be after its first payment.');
      }
      if (amountPaise < repaid) {
        throw StateError('Amount cannot be less than the amount already paid.');
      }
      if (amountPaise == repaid) {
        throw StateError(
          'Use Add payment to settle an entry instead of editing it.',
        );
      }
      await (_database.update(
        _database.khataEntries,
      )..where((row) => row.id.equals(entryId))).write(
        KhataEntriesCompanion(
          amountPaise: Value(amountPaise),
          entryDate: Value(entryDate),
          dueDate: Value(dueDate),
          note: Value(_optionalNote(note)),
          updatedAt: Value(_now()),
        ),
      );
    });
  }

  /// Soft-deletes an entry that has no repayments recorded against it.
  Future<void> deleteEntry(String entryId) {
    return _database.transaction(() async {
      _requireNotFromSettlement(await _requireActiveEntry(entryId));
      if (await _inSettlement(entryId)) {
        throw StateError('Undo the settlement first.');
      }
      if (await _repaidPaise(entryId) > 0) {
        throw StateError(
          'Entries with payments cannot be deleted. Remove the payments first.',
        );
      }
      final now = _now();
      await (_database.update(
        _database.khataEntries,
      )..where((row) => row.id.equals(entryId))).write(
        KhataEntriesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
    });
  }

  /// Records a repayment. Overpayment is rejected.
  Future<String> recordRepayment({
    required String entryId,
    required int amountPaise,
    required int repaymentDate,
    String? note,
  }) {
    _requireAmount(amountPaise);
    return _database.transaction(() async {
      final entry = await _requireActiveEntry(entryId);
      final outstanding = entry.amountPaise - await _repaidPaise(entryId);
      if (outstanding <= 0) {
        throw StateError('This entry is already settled.');
      }
      if (amountPaise > outstanding) {
        throw StateError('Payment cannot be more than what is due.');
      }
      if (repaymentDate < entry.entryDate) {
        throw StateError('Payment date cannot be before the entry date.');
      }
      final now = _now();
      final id = _uuid.v4();
      await _database
          .into(_database.khataRepayments)
          .insert(
            KhataRepaymentsCompanion.insert(
              id: id,
              entryId: entryId,
              amountPaise: amountPaise,
              note: Value(_optionalNote(note)),
              repaymentDate: repaymentDate,
              createdAt: now,
              updatedAt: now,
            ),
          );
      return id;
    });
  }

  /// Removes a repayment. On a settled entry only the most recent repayment
  /// can be removed, which reopens the entry; this is how a mistaken
  /// settlement is undone.
  Future<void> deleteRepayment(String repaymentId) {
    return _database.transaction(() async {
      final repayment =
          await (_database.select(_database.khataRepayments)
                ..where((row) => row.id.equals(repaymentId))
                ..where((row) => row.deletedAt.isNull()))
              .getSingleOrNull();
      if (repayment == null) throw StateError('Payment not found.');
      if (repayment.settlementId != null) {
        throw StateError(
          'This payment is part of a settlement. Undo the settlement instead.',
        );
      }
      final entry = await _requireActiveEntry(repayment.entryId);
      if (await _repaidPaise(entry.id) >= entry.amountPaise) {
        final latest = await latestRepaymentId(entry.id);
        if (latest != repaymentId) {
          throw StateError(
            'Only the most recent payment can be removed from a settled entry.',
          );
        }
      }
      final now = _now();
      await (_database.update(
        _database.khataRepayments,
      )..where((row) => row.id.equals(repaymentId))).write(
        KhataRepaymentsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
    });
  }

  /// Records one payment against a person's open entries in [direction]
  /// (`lent`: they paid you, `borrowed`: you paid them), settling the oldest
  /// first. Pass [entryId] to restrict it to one entry.
  ///
  /// Any amount above what is due is rejected unless [allowExcess] is set, in
  /// which case it becomes a new entry in the opposite direction dated
  /// [paymentDate]. Everything happens in one transaction.
  Future<KhataPaymentResult> recordPayment({
    required String personId,
    required String direction,
    required int amountPaise,
    required int paymentDate,
    String? entryId,
    String? note,
    bool allowExcess = false,
  }) {
    _requireDirection(direction);
    _requireAmount(amountPaise);
    final normalizedNote = _optionalNote(note);
    return _database.transaction(() async {
      final entries = (await _entriesQuery(
        personId,
      ).get()).map(_entryItem).toList();
      final scoped = entryId == null
          ? entries
          : entries.where((item) => item.entry.id == entryId).toList();
      if (entryId != null && scoped.isEmpty) {
        throw StateError('Entry not found.');
      }
      final open = scoped
          .where((item) => !item.isSettled && item.entry.direction == direction)
          .toList();
      if (open.isEmpty) throw StateError('Nothing is due.');
      final plan = planKhataPayment(
        entries: scoped,
        direction: direction,
        amountPaise: amountPaise,
        paymentDate: paymentDate,
      );
      if (plan.allocations.isEmpty) {
        throw StateError('Payment date cannot be before the entry date.');
      }
      if (plan.excessPaise > 0 && !allowExcess) {
        throw StateError('Payment is more than the amount due.');
      }
      final now = _now();
      final ids = <String>[];
      for (final allocation in plan.allocations) {
        final id = _uuid.v4();
        await _database
            .into(_database.khataRepayments)
            .insert(
              KhataRepaymentsCompanion.insert(
                id: id,
                entryId: allocation.item.entry.id,
                amountPaise: allocation.paise,
                note: Value(normalizedNote),
                repaymentDate: paymentDate,
                createdAt: now,
                updatedAt: now,
              ),
            );
        ids.add(id);
      }
      String? excessId;
      if (plan.excessPaise > 0) {
        excessId = _uuid.v4();
        await _database
            .into(_database.khataEntries)
            .insert(
              KhataEntriesCompanion.insert(
                id: excessId,
                personId: personId,
                direction: khataOppositeDirection(direction),
                amountPaise: plan.excessPaise,
                note: Value(
                  'Extra from payment on ${DateOnly.format(paymentDate)}',
                ),
                entryDate: paymentDate,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
      return KhataPaymentResult(
        repaymentIds: ids,
        settledCount: plan.settledCount,
        excessEntryId: excessId,
        excessPaise: plan.excessPaise,
      );
    });
  }

  /// Reverses [recordPayment]: removes the extra entry and every repayment it
  /// created. Rows changed since then are left alone.
  Future<void> undoPayment(KhataPaymentResult result) {
    return _database.transaction(() async {
      final now = _now();
      final excessId = result.excessEntryId;
      if (excessId != null && await _repaidPaise(excessId) == 0) {
        await (_database.update(_database.khataEntries)
              ..where((row) => row.id.equals(excessId))
              ..where((row) => row.deletedAt.isNull()))
            .write(
              KhataEntriesCompanion(
                deletedAt: Value(now),
                updatedAt: Value(now),
              ),
            );
      }
      await (_database.update(_database.khataRepayments)
            ..where((row) => row.id.isIn(result.repaymentIds))
            ..where((row) => row.deletedAt.isNull()))
          .write(
            KhataRepaymentsCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    });
  }

  /// Settles up with a person in one transaction: cancels the smaller side
  /// total against the other side when [adjust] is set, then records
  /// [cashPaise] (default: the net) against the larger side, oldest entries
  /// first. Every row written shares one settlement id.
  ///
  /// Cash above what is due is rejected unless [allowExcess] is set, in which
  /// case it becomes a new entry in the opposite direction.
  Future<KhataSettlementResult> recordSettlement({
    required String personId,
    required int paymentDate,
    int? cashPaise,
    bool adjust = true,
    String? note,
    bool allowExcess = false,
  }) {
    if (cashPaise != null &&
        (cashPaise < 0 || cashPaise > khataMaxAmountPaise)) {
      throw ArgumentError.value(
        cashPaise,
        'cashPaise',
        'Amount cannot be negative or too large.',
      );
    }
    final normalizedNote = _optionalNote(note);
    return _database.transaction(() async {
      final entries = (await _entriesQuery(
        personId,
      ).get()).map(_entryItem).toList();
      if (entries.every((item) => item.isSettled)) {
        throw StateError('Nothing is due.');
      }
      final plan = planKhataSettlement(
        entries: entries,
        paymentDate: paymentDate,
        cashPaise: cashPaise,
        adjust: adjust,
      );
      if (plan.allocations.isEmpty) {
        throw StateError('Payment date cannot be before the entry date.');
      }
      if (plan.excessPaise > 0 && (!allowExcess || plan.direction == null)) {
        throw StateError('Payment is more than the amount due.');
      }
      // A settlement clears the balance: when something is left to pay,
      // some of it must be paid.
      if (plan.direction != null && plan.cashPaise == 0) {
        throw StateError('Enter an amount greater than zero.');
      }
      if (plan.affected.isEmpty) throw StateError('Nothing is due.');
      final settlementId = _uuid.v4();
      final now = _now();
      final ids = <String>[];
      // The note goes on the cash rows; with no cash, on the first row so
      // it is not lost.
      var noteForAdjustment = plan.cashPaise == 0;
      Future<void> insert(
        KhataSettlementAllocation allocation,
        String kind,
        int paise,
      ) async {
        if (paise <= 0) return;
        final id = _uuid.v4();
        final withNote = kind == khataCashKind || noteForAdjustment;
        noteForAdjustment = false;
        await _database
            .into(_database.khataRepayments)
            .insert(
              KhataRepaymentsCompanion.insert(
                id: id,
                entryId: allocation.item.entry.id,
                amountPaise: paise,
                note: Value(withNote ? normalizedNote : null),
                repaymentDate: paymentDate,
                createdAt: now,
                updatedAt: now,
                kind: Value(kind),
                settlementId: Value(settlementId),
              ),
            );
        ids.add(id);
      }

      for (final allocation in plan.allocations) {
        await insert(allocation, khataAdjustmentKind, allocation.adjustedPaise);
        await insert(allocation, khataCashKind, allocation.cashPaise);
      }
      String? excessId;
      if (plan.excessPaise > 0) {
        excessId = _uuid.v4();
        await _database
            .into(_database.khataEntries)
            .insert(
              KhataEntriesCompanion.insert(
                id: excessId,
                personId: personId,
                direction: khataOppositeDirection(plan.direction!),
                amountPaise: plan.excessPaise,
                note: Value(
                  'Extra from settlement on ${DateOnly.format(paymentDate)}',
                ),
                entryDate: paymentDate,
                createdAt: now,
                updatedAt: now,
                settlementId: Value(settlementId),
              ),
            );
      }
      return KhataSettlementResult(
        settlementId: settlementId,
        repaymentIds: ids,
        settledCount: plan.settledCount,
        adjustedPaise: plan.adjustPaise,
        cashPaise: plan.cashPaise,
        direction: plan.cashPaise > 0 ? plan.direction : null,
        excessEntryId: excessId,
        excessPaise: plan.excessPaise,
      );
    });
  }

  /// Reverses a settlement: removes every row it wrote and its extra entry.
  /// Removing rows only reopens entries, so this is always allowed, unless
  /// the extra entry has payments of its own.
  Future<void> undoSettlement(String settlementId) {
    return _database.transaction(() async {
      final extras =
          await (_database.select(_database.khataEntries)
                ..where((row) => row.settlementId.equals(settlementId))
                ..where((row) => row.deletedAt.isNull()))
              .get();
      for (final extra in extras) {
        final payments =
            await (_database.select(_database.khataRepayments)
                  ..where((row) => row.entryId.equals(extra.id))
                  ..where((row) => row.deletedAt.isNull()))
                .get();
        if (payments.any((row) => row.settlementId != null)) {
          throw StateError('Undo the later settlement first.');
        }
        if (payments.isNotEmpty) {
          throw StateError('Remove the payments on the extra entry first.');
        }
      }
      final now = _now();
      await (_database.update(_database.khataRepayments)
            ..where((row) => row.settlementId.equals(settlementId))
            ..where((row) => row.deletedAt.isNull()))
          .write(
            KhataRepaymentsCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await (_database.update(_database.khataEntries)
            ..where((row) => row.settlementId.equals(settlementId))
            ..where((row) => row.deletedAt.isNull()))
          .write(
            KhataEntriesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
          );
    });
  }

  /// Settlements with [personId], newest first.
  Stream<List<KhataSettlementSummary>> watchSettlements(String personId) =>
      _watchSettlementDetails(personId: personId);

  /// One settlement, or null when it was undone or never existed.
  Stream<KhataSettlementDetail?> watchSettlement(String settlementId) =>
      _watchSettlementDetails(
        settlementId: settlementId,
      ).map((details) => details.firstOrNull);

  /// Every settlement row (repayments, plus the extra entry) joined with
  /// its active entry and person, grouped per settlement in Dart.
  Stream<List<KhataSettlementDetail>> _watchSettlementDetails({
    String? personId,
    String? settlementId,
  }) {
    final key = personId ?? settlementId!;
    final byPerson = personId != null;
    return _database
        .customSelect(
          '''
      SELECT e.*, p.name AS person_name, COALESCE(r.repaid, 0) AS repaid,
        s.settlement_id AS s_settlement_id, s.kind AS s_kind,
        s.amount_paise AS s_amount, s.note AS s_note,
        s.repayment_date AS s_date, s.created_at AS s_created_at,
        (SELECT COALESCE(SUM(b.amount_paise), 0) FROM khata_repayments b
          WHERE b.entry_id = e.id AND b.deleted_at IS NULL
            AND b.created_at < s.created_at
            AND (b.settlement_id IS NULL
              OR b.settlement_id <> s.settlement_id)) AS s_paid_before,
        0 AS s_is_extra
      FROM khata_repayments s
      INNER JOIN khata_entries e ON e.id = s.entry_id AND e.deleted_at IS NULL
      INNER JOIN khata_people p ON p.id = e.person_id
      $_repaidSubquery
      WHERE s.deleted_at IS NULL AND s.settlement_id IS NOT NULL
        AND ${byPerson ? 'e.person_id' : 's.settlement_id'} = ?
      UNION ALL
      SELECT e.*, p.name AS person_name, COALESCE(r.repaid, 0) AS repaid,
        e.settlement_id AS s_settlement_id, NULL AS s_kind,
        0 AS s_amount, NULL AS s_note,
        e.entry_date AS s_date, e.created_at AS s_created_at,
        0 AS s_paid_before,
        1 AS s_is_extra
      FROM khata_entries e
      INNER JOIN khata_people p ON p.id = e.person_id
      $_repaidSubquery
      WHERE e.deleted_at IS NULL AND e.settlement_id IS NOT NULL
        AND ${byPerson ? 'e.person_id' : 'e.settlement_id'} = ?
      ''',
          variables: [Variable.withString(key), Variable.withString(key)],
          readsFrom: {
            _database.khataPeople,
            _database.khataEntries,
            _database.khataRepayments,
          },
        )
        .watch()
        .map(_groupSettlements);
  }

  List<KhataSettlementDetail> _groupSettlements(List<QueryRow> rows) {
    final groups = <String, List<QueryRow>>{};
    for (final row in rows) {
      groups
          .putIfAbsent(row.read<String>('s_settlement_id'), () => [])
          .add(row);
    }
    int byAge(KhataEntryItem a, KhataEntryItem b) {
      final byDate = a.entry.entryDate.compareTo(b.entry.entryDate);
      return byDate != 0
          ? byDate
          : a.entry.createdAt.compareTo(b.entry.createdAt);
    }

    final details = <KhataSettlementDetail>[];
    for (final MapEntry(key: id, value: group) in groups.entries) {
      final paid = [
        for (final row in group)
          if (row.read<int>('s_is_extra') == 0) row,
      ];
      // Every row of the settlement was removed: it no longer exists.
      if (paid.isEmpty) continue;
      final items = <String, KhataEntryItem>{};
      final adjusted = <String, int>{};
      final cash = <String, int>{};
      final paidBefore = <String, int>{};
      String? cashNote;
      String? anyNote;
      for (final row in paid) {
        final item = _entryItem(row);
        final entryId = item.entry.id;
        final amount = row.read<int>('s_amount');
        items[entryId] = item;
        paidBefore[entryId] = row.read<int>('s_paid_before');
        final rowNote = row.readNullable<String>('s_note');
        anyNote ??= rowNote;
        if (row.readNullable<String>('s_kind') == khataAdjustmentKind) {
          adjusted[entryId] = (adjusted[entryId] ?? 0) + amount;
        } else {
          cash[entryId] = (cash[entryId] ?? 0) + amount;
          cashNote ??= rowNote;
        }
      }
      final note = cashNote ?? anyNote;
      final ordered = items.values.toList()..sort(byAge);
      final lines = [
        for (final item in ordered)
          KhataSettlementLine(
            item: item,
            adjustedPaise: adjusted[item.entry.id] ?? 0,
            cashPaise: cash[item.entry.id] ?? 0,
            dueBeforePaise:
                item.entry.amountPaise - (paidBefore[item.entry.id] ?? 0),
          ),
      ];
      final receivable = lines.where((line) => line.item.isLent).toList();
      final payable = lines.where((line) => !line.item.isLent).toList();
      final cashLine = lines.where((line) => line.cashPaise > 0).firstOrNull;
      final extra = [
        for (final row in group)
          if (row.read<int>('s_is_extra') == 1) _entryItem(row),
      ].firstOrNull;
      details.add(
        KhataSettlementDetail(
          settlementId: id,
          personId: paid.first.read<String>('person_id'),
          personName: paid.first.read<String>('person_name'),
          date: paid.first.read<int>('s_date'),
          createdAt: paid.first.read<int>('s_created_at'),
          adjustedPaise: receivable.fold(
            0,
            (sum, line) => sum + line.adjustedPaise,
          ),
          cashPaise: lines.fold(0, (sum, line) => sum + line.cashPaise),
          cashDirection: cashLine?.item.entry.direction,
          entryCount: lines.length,
          excessPaise: extra?.entry.amountPaise ?? 0,
          receivable: receivable,
          payable: payable,
          note: note,
          excessEntry: extra,
        ),
      );
    }
    details.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      return byDate != 0 ? byDate : b.createdAt.compareTo(a.createdAt);
    });
    return details;
  }

  /// Adds more money to an open entry, for example a second loan on the same
  /// terms. Settled entries stay locked; record a new entry instead.
  Future<void> topUpEntry({required String entryId, required int amountPaise}) {
    _requireAmount(amountPaise);
    return _database.transaction(() async {
      final entry = await _requireActiveEntry(entryId);
      _requireNotFromSettlement(entry);
      if (await _repaidPaise(entryId) >= entry.amountPaise) {
        throw StateError('Settled entries cannot be topped up.');
      }
      // A settlement's math is fixed against the entry amount it saw.
      if (await _inSettlement(entryId)) {
        throw StateError('Undo the settlement first.');
      }
      final total = entry.amountPaise + amountPaise;
      _requireAmount(total);
      await (_database.update(
        _database.khataEntries,
      )..where((row) => row.id.equals(entryId))).write(
        KhataEntriesCompanion(
          amountPaise: Value(total),
          updatedAt: Value(_now()),
        ),
      );
    });
  }

  /// Every active repayment on an active entry, oldest first, optionally for
  /// one person (export and statements).
  Future<List<KhataRepaymentRow>> activeRepayments({String? personId}) {
    final query =
        _database.select(_database.khataRepayments).join([
            innerJoin(
              _database.khataEntries,
              _database.khataEntries.id.equalsExp(
                _database.khataRepayments.entryId,
              ),
            ),
          ])
          ..where(_database.khataRepayments.deletedAt.isNull())
          ..where(_database.khataEntries.deletedAt.isNull())
          ..orderBy([
            OrderingTerm.asc(_database.khataRepayments.repaymentDate),
            OrderingTerm.asc(_database.khataRepayments.createdAt),
          ]);
    if (personId != null) {
      query.where(_database.khataEntries.personId.equals(personId));
    }
    return query.map((row) => row.readTable(_database.khataRepayments)).get();
  }

  /// The most recently recorded active repayment for [entryId], if any.
  Future<String?> latestRepaymentId(String entryId) async {
    final row =
        await (_database.select(_database.khataRepayments)
              ..where((r) => r.entryId.equals(entryId) & r.deletedAt.isNull())
              ..orderBy([
                (r) => OrderingTerm.desc(r.createdAt),
                (r) => OrderingTerm.desc(r.repaymentDate),
              ])
              ..limit(1))
            .getSingleOrNull();
    return row?.id;
  }

  Future<KhataEntryRow> _requireActiveEntry(String entryId) async {
    final entry =
        await (_database.select(_database.khataEntries)
              ..where((row) => row.id.equals(entryId))
              ..where((row) => row.deletedAt.isNull()))
            .getSingleOrNull();
    if (entry == null) throw StateError('Entry not found.');
    return entry;
  }

  /// The extra entry a settlement created changes only by undoing it.
  static void _requireNotFromSettlement(KhataEntryRow entry) {
    if (entry.settlementId != null) {
      throw StateError('Undo the settlement first.');
    }
  }

  /// Whether an active settlement has payments on this entry.
  Future<bool> _inSettlement(String entryId) async {
    final rows =
        await (_database.select(_database.khataRepayments)
              ..where(
                (row) =>
                    row.entryId.equals(entryId) &
                    row.deletedAt.isNull() &
                    row.settlementId.isNotNull(),
              )
              ..limit(1))
            .get();
    return rows.isNotEmpty;
  }

  /// The date of the earliest active payment on this entry, if any.
  Future<int?> _firstPaymentDate(String entryId) async {
    final row = await _database
        .customSelect(
          'SELECT MIN(repayment_date) AS first_date FROM khata_repayments '
          'WHERE entry_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(entryId)],
          readsFrom: {_database.khataRepayments},
        )
        .getSingle();
    return row.read<int?>('first_date');
  }

  Future<int> _repaidPaise(String entryId) async {
    final row = await _database
        .customSelect(
          'SELECT COALESCE(SUM(amount_paise), 0) AS repaid FROM khata_repayments '
          'WHERE entry_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(entryId)],
          readsFrom: {_database.khataRepayments},
        )
        .getSingle();
    return row.read<int>('repaid');
  }

  static String _requireName(String name) {
    final normalized = name.trim();
    if (normalized.isEmpty || normalized.length > 100) {
      throw ArgumentError.value(name, 'name', 'Enter a name.');
    }
    return normalized;
  }

  static void _requireDirection(String direction) {
    if (direction != khataLent && direction != khataBorrowed) {
      throw ArgumentError.value(direction, 'direction');
    }
  }

  static void _requireAmount(int amountPaise) {
    if (amountPaise <= 0 || amountPaise > khataMaxAmountPaise) {
      throw ArgumentError.value(
        amountPaise,
        'amountPaise',
        'Amount must be positive.',
      );
    }
  }

  static void _requireDueDate(int entryDate, int? dueDate) {
    if (dueDate != null && dueDate < entryDate) {
      throw ArgumentError.value(
        dueDate,
        'dueDate',
        'Due date cannot be before the entry date.',
      );
    }
  }

  static String? _optional(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String? _optionalNote(String? value) {
    final trimmed = _optional(value);
    if (trimmed != null && trimmed.length > 500) {
      throw ArgumentError.value(value, 'note', 'Use up to 500 characters.');
    }
    return trimmed;
  }

  static int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;
}
