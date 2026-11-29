import '../../../core/formatting/date_timestamp.dart';
import '../../transactions/data/transactions_repository.dart';

const _calendarMonthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

class SimpleReportCalendarDay {
  const SimpleReportCalendarDay({
    required this.date,
    required this.income,
    required this.expense,
    required this.transactions,
    required this.isToday,
    required this.isFuture,
  });

  /// UTC-midnight milliseconds for the day.
  final int date;
  final int income;
  final int expense;
  final List<TransactionHistoryItem> transactions;
  final bool isToday;
  final bool isFuture;

  int get count => transactions.length;
}

class SimpleReportWeek {
  const SimpleReportWeek({
    required this.firstDay,
    required this.lastDay,
    required this.fromDate,
    required this.throughDate,
    required this.income,
    required this.expense,
    required this.isCurrent,
    required this.isFuture,
  });

  final int firstDay;
  final int lastDay;
  final int fromDate;
  final int throughDate;
  final int income;
  final int expense;
  final bool isCurrent;
  final bool isFuture;

  int get balance => income - expense;

  String label(int month) =>
      '$firstDay–$lastDay ${_calendarMonthNames[month - 1]}';
}

class SimpleReportCalendar {
  const SimpleReportCalendar({
    required this.year,
    required this.month,
    required this.leadingBlankCells,
    required this.cells,
    required this.weeks,
  });

  final int year;
  final int month;

  /// Number of Sunday-first calendar cells before the first day of the month.
  final int leadingBlankCells;

  /// Month days padded with nulls to complete the final calendar row.
  final List<SimpleReportCalendarDay?> cells;
  final List<SimpleReportWeek> weeks;

  static SimpleReportCalendar build({
    required int anchor,
    required int today,
    required List<TransactionHistoryItem> transactions,
  }) {
    final date = DateOnly.fromUtcEpochMilliseconds(anchor);
    final firstDayDate = DateTime.utc(date.year, date.month, 1);
    final daysInMonth = DateTime.utc(date.year, date.month + 1, 0).day;
    final leading = firstDayDate.weekday % 7;
    final todayDate = DateOnly.fromUtcEpochMilliseconds(today);
    final currentMonth =
        todayDate.year == date.year && todayDate.month == date.month;
    final itemsByDay = <int, List<TransactionHistoryItem>>{
      for (var day = 1; day <= daysInMonth; day++)
        day: <TransactionHistoryItem>[],
    };

    for (final item in transactions) {
      final transactionDate = DateOnly.fromUtcEpochMilliseconds(
        item.transaction.transactionDate,
      );
      if (transactionDate.year != date.year ||
          transactionDate.month != date.month ||
          item.transaction.transactionDate > today) {
        continue;
      }
      itemsByDay[transactionDate.day]!.add(item);
    }

    final days = <SimpleReportCalendarDay>[];
    for (var day = 1; day <= daysInMonth; day++) {
      final dayDate = DateTime.utc(date.year, date.month, day);
      final dayItems = List<TransactionHistoryItem>.unmodifiable(
        itemsByDay[day]!,
      );
      var income = 0;
      var expense = 0;
      for (final item in dayItems) {
        if (item.transaction.type == 'income') {
          income += item.transaction.amountPaise;
        } else {
          expense += item.transaction.amountPaise;
        }
      }
      days.add(
        SimpleReportCalendarDay(
          date: dayDate.millisecondsSinceEpoch,
          income: income,
          expense: expense,
          transactions: dayItems,
          isToday: currentMonth && day == todayDate.day,
          isFuture: dayDate.millisecondsSinceEpoch > today,
        ),
      );
    }

    final cellCount = ((leading + daysInMonth + 6) ~/ 7) * 7;
    final cells = List<SimpleReportCalendarDay?>.filled(cellCount, null);
    for (var day = 1; day <= daysInMonth; day++) {
      cells[leading + day - 1] = days[day - 1];
    }

    final weekCount = cellCount ~/ 7;
    final weeks = <SimpleReportWeek>[];
    for (var weekIndex = 0; weekIndex < weekCount; weekIndex++) {
      final weekDays = [
        for (final day in days)
          if ((leading + DateOnly.fromUtcEpochMilliseconds(day.date).day - 1) ~/
                  7 ==
              weekIndex)
            day,
      ];
      final firstDay = DateOnly.fromUtcEpochMilliseconds(
        weekDays.first.date,
      ).day;
      final lastDay = DateOnly.fromUtcEpochMilliseconds(weekDays.last.date).day;
      final isCurrent =
          currentMonth && todayDate.day >= firstDay && todayDate.day <= lastDay;
      weeks.add(
        SimpleReportWeek(
          firstDay: firstDay,
          lastDay: lastDay,
          fromDate: DateTime.utc(
            date.year,
            date.month,
            firstDay,
          ).millisecondsSinceEpoch,
          throughDate: DateTime.utc(
            date.year,
            date.month,
            lastDay,
          ).millisecondsSinceEpoch,
          income: weekDays.fold(0, (sum, day) => sum + day.income),
          expense: weekDays.fold(0, (sum, day) => sum + day.expense),
          isCurrent: isCurrent,
          isFuture:
              DateTime.utc(
                date.year,
                date.month,
                firstDay,
              ).millisecondsSinceEpoch >
              today,
        ),
      );
    }

    return SimpleReportCalendar(
      year: date.year,
      month: date.month,
      leadingBlankCells: leading,
      cells: List<SimpleReportCalendarDay?>.unmodifiable(cells),
      weeks: List<SimpleReportWeek>.unmodifiable(weeks),
    );
  }
}
