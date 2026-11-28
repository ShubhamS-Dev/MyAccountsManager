import '../../../core/formatting/date_timestamp.dart';
import '../../../core/time/day_range.dart';

enum SimpleReportPeriod { month, year, allTime }

class SimpleReportPeriodRange {
  const SimpleReportPeriodRange._();

  static DayRange month(int anchor) {
    final date = DateOnly.fromUtcEpochMilliseconds(anchor);
    return DayRange(
      DateTime.utc(date.year, date.month, 1).millisecondsSinceEpoch,
      DateTime.utc(date.year, date.month + 1, 0).millisecondsSinceEpoch,
    );
  }

  static DayRange year(int anchor) {
    final date = DateOnly.fromUtcEpochMilliseconds(anchor);
    return DayRange(
      DateTime.utc(date.year, 1, 1).millisecondsSinceEpoch,
      DateTime.utc(date.year, 12, 31).millisecondsSinceEpoch,
    );
  }

  static DayRange allTime(int firstTransaction, int today) =>
      DayRange(month(firstTransaction).from, month(today).through);

  static int shiftMonth(int anchor, int delta) {
    final date = DateOnly.fromUtcEpochMilliseconds(anchor);
    return DateTime.utc(
      date.year,
      date.month + delta,
      1,
    ).millisecondsSinceEpoch;
  }

  static int shiftYear(int anchor, int delta) {
    final date = DateOnly.fromUtcEpochMilliseconds(anchor);
    return DateTime.utc(
      date.year + delta,
      date.month,
      1,
    ).millisecondsSinceEpoch;
  }

  static bool canAdvance(SimpleReportPeriod period, int anchor, int today) {
    final current = DateOnly.fromUtcEpochMilliseconds(today);
    return switch (period) {
      SimpleReportPeriod.month =>
        shiftMonth(anchor, 1) <=
            DateTime.utc(current.year, current.month, 1).millisecondsSinceEpoch,
      SimpleReportPeriod.year =>
        shiftYear(anchor, 1) <=
            DateTime.utc(current.year, 1, 1).millisecondsSinceEpoch,
      SimpleReportPeriod.allTime => false,
    };
  }
}
