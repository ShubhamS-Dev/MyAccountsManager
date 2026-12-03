import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_form_widgets.dart';
import '../../../app/app_theme.dart';
import '../../../app/app_widgets.dart';
import '../../../app/privacy_state.dart';
import '../../../core/database/app_database.dart';
import '../../../core/formatting/date_timestamp.dart';
import '../../../core/formatting/money_formatter.dart';
import '../../../core/time/today_provider.dart';
import '../../accounts/accounts_providers.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/transactions_providers.dart';
import '../domain/report.dart';
import '../domain/report_formatters.dart';
import '../domain/simple_report_calendar.dart';
import '../domain/simple_report_period.dart';
import '../reports_view_mode.dart';
import 'simple_report_transactions_sheet.dart';

const _categoryCountColumnWidth = 34.0;
const _categoryAmountColumnWidth = 96.0;
const _categoryPercentColumnWidth = 64.0;
const _categoryColumnGap = AppSpacing.xs;

class SimpleReportsPage extends ConsumerStatefulWidget {
  const SimpleReportsPage({super.key});

  @override
  ConsumerState<SimpleReportsPage> createState() => _SimpleReportsPageState();
}

class _SimpleReportsPageState extends ConsumerState<SimpleReportsPage> {
  SimpleReportPeriod _period = SimpleReportPeriod.month;
  int? _anchor;
  String? _accountId;
  bool _categoryIncome = false;
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// Home's expense card opens this view on the current month's expenses.
  void _showCurrentMonth() {
    setState(() {
      _period = SimpleReportPeriod.month;
      _anchor = null;
      _accountId = null;
      _categoryIncome = false;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  Future<void> _chooseAccount(List<AccountRow> accounts) async {
    final selected = await showModalBottomSheet<String?>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Text('Account', style: AppTypography.screenTitle),
            ),
            ListTile(
              title: const Text('All accounts'),
              trailing: _accountId == null
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(sheetContext),
            ),
            for (final account in accounts)
              ListTile(
                title: Text(account.name),
                trailing: account.id == _accountId
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(sheetContext, account.id),
              ),
          ],
        ),
      ),
    );
    if (selected != null || _accountId != null) {
      setState(() => _accountId = selected);
    }
  }

  Future<void> _chooseMonth({
    required int year,
    required int currentMonth,
    required int firstTransaction,
    required int today,
  }) async {
    final month = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _MonthPickerSheet(
        year: year,
        selectedMonth: currentMonth,
        firstTransaction: firstTransaction,
        today: today,
      ),
    );
    if (month != null && mounted) {
      setState(
        () => _anchor = DateTime.utc(year, month, 1).millisecondsSinceEpoch,
      );
    }
  }

  Future<void> _chooseYear({
    required int currentYear,
    required int currentMonth,
    required int firstTransaction,
    required int today,
  }) async {
    final year = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _YearPickerSheet(
        selectedYear: currentYear,
        firstYear: DateOnly.fromUtcEpochMilliseconds(firstTransaction).year,
        lastYear: DateOnly.fromUtcEpochMilliseconds(today).year,
      ),
    );
    if (year == null || !mounted) return;

    final firstDate = DateOnly.fromUtcEpochMilliseconds(firstTransaction);
    final todayDate = DateOnly.fromUtcEpochMilliseconds(today);
    var month = _period == SimpleReportPeriod.month ? currentMonth : 1;
    if (year == todayDate.year && month > todayDate.month) {
      month = todayDate.month;
    }
    if (year == firstDate.year && month < firstDate.month) {
      month = firstDate.month;
    }
    setState(
      () => _anchor = DateTime.utc(year, month, 1).millisecondsSinceEpoch,
    );
  }

  Future<void> _showTransactions({
    required String title,
    required String subtitle,
    required List<TransactionHistoryItem> transactions,
    required bool hidden,
  }) async {
    final sorted = List<TransactionHistoryItem>.of(transactions)
      ..sort((a, b) {
        final amountOrder = b.transaction.amountPaise.compareTo(
          a.transaction.amountPaise,
        );
        if (amountOrder != 0) return amountOrder;
        return b.transaction.transactionDate.compareTo(
          a.transaction.transactionDate,
        );
      });
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SimpleReportTransactionsSheet(
        title: title,
        subtitle: subtitle,
        transactions: sorted,
        hidden: hidden,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(reportsCurrentMonthRequestProvider, (_, __) {
      _showCurrentMonth();
    });
    final today = ref.watch(todayProvider);
    final anchor = _anchor ?? today;
    final history = ref.watch(
      transactionHistoryProvider(const TransactionHistoryFilter()),
    );
    final accounts =
        ref.watch(allAccountsProvider).valueOrNull ?? const <AccountRow>[];
    final hidden = ref.watch(amountsHiddenProvider);
    final scheme = Theme.of(context).colorScheme;

    return history.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => Center(
        child: TextButton(
          onPressed: () => ref.invalidate(
            transactionHistoryProvider(const TransactionHistoryFilter()),
          ),
          child: const Text('Could not load reports. Retry'),
        ),
      ),
      data: (items) {
        final dates = items
            .map((item) => item.transaction.transactionDate)
            .toList();
        dates.sort();
        final historicalDates = dates.where((date) => date <= today).toList();
        final firstTransaction = historicalDates.isEmpty
            ? today
            : historicalDates.first;
        final range = switch (_period) {
          SimpleReportPeriod.month => SimpleReportPeriodRange.month(anchor),
          SimpleReportPeriod.year => SimpleReportPeriodRange.year(anchor),
          SimpleReportPeriod.allTime =>
            historicalDates.isEmpty
                ? SimpleReportPeriodRange.month(today)
                : SimpleReportPeriodRange.allTime(firstTransaction, today),
        };
        final filter = ReportFilter(range: range, accountId: _accountId);
        final data = ReportData.build(items, filter, today);
        final calendar = _period == SimpleReportPeriod.month
            ? SimpleReportCalendar.build(
                anchor: anchor,
                today: today,
                transactions: data.transactions,
              )
            : null;
        final categoryData = ReportData.build(
          items,
          filter.copyWith(type: _categoryIncome ? 'income' : 'expense'),
          today,
          includeFullCategoryTable: true,
        );
        final previousMonth = ReportData.build(
          items,
          ReportFilter(
            range: SimpleReportPeriodRange.month(
              SimpleReportPeriodRange.shiftMonth(today, -1),
            ),
            accountId: _accountId,
          ),
          today,
        );
        final accountName = accounts
            .where((account) => account.id == _accountId)
            .map((account) => account.name)
            .firstOrNull;
        final previousMonthCaption = _period == SimpleReportPeriod.month
            ? ' Last month\'s expenses were '
                  '${hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(previousMonth.expense)}.'
            : '';

        return ListView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.md,
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _chooseAccount(accounts),
                    icon: const Icon(Icons.account_balance_wallet_outlined),
                    label: Text(
                      accountName ?? 'All accounts',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                IconButton(
                  tooltip: 'Export this report',
                  onPressed: () => context.push('/more/export'),
                  icon: const Icon(Icons.file_upload_outlined),
                  constraints: const BoxConstraints.tightFor(
                    width: AppSpacing.touchTarget,
                    height: AppSpacing.touchTarget,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            AppSegmentedControl<SimpleReportPeriod>(
              options: const [
                SegmentOption(value: SimpleReportPeriod.month, label: 'Month'),
                SegmentOption(value: SimpleReportPeriod.year, label: 'Year'),
                SegmentOption(
                  value: SimpleReportPeriod.allTime,
                  label: 'All time',
                ),
              ],
              selected: _period,
              onChanged: (period) => setState(() {
                _period = period;
                _anchor ??= today;
              }),
            ),
            if (_period != SimpleReportPeriod.allTime ||
                historicalDates.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              if (_period == SimpleReportPeriod.allTime)
                Center(
                  child: Text(
                    '${_monthYear(range.from)} – ${_monthYear(today)}',
                    style: AppTypography.sectionTitle,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              else
                Row(
                  children: [
                    SizedBox(
                      width: AppSpacing.touchTarget,
                      height: AppSpacing.touchTarget,
                      child: IconButton(
                        tooltip: 'Previous ${_period.name}',
                        onPressed: () => setState(
                          () => _anchor = _period == SimpleReportPeriod.month
                              ? SimpleReportPeriodRange.shiftMonth(anchor, -1)
                              : SimpleReportPeriodRange.shiftYear(anchor, -1),
                        ),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: _period == SimpleReportPeriod.month
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _PeriodPickerButton(
                                    actionKey: const ValueKey(
                                      'simple-report-month-picker',
                                    ),
                                    label: _monthName(
                                      DateOnly.fromUtcEpochMilliseconds(
                                        anchor,
                                      ).month,
                                    ),
                                    tooltip: 'Choose month',
                                    onTap: () => _chooseMonth(
                                      year: DateOnly.fromUtcEpochMilliseconds(
                                        anchor,
                                      ).year,
                                      currentMonth:
                                          DateOnly.fromUtcEpochMilliseconds(
                                            anchor,
                                          ).month,
                                      firstTransaction: firstTransaction,
                                      today: today,
                                    ),
                                  ),
                                  _PeriodPickerButton(
                                    actionKey: const ValueKey(
                                      'simple-report-month-year-picker',
                                    ),
                                    label: DateOnly.fromUtcEpochMilliseconds(
                                      anchor,
                                    ).year.toString(),
                                    tooltip: 'Choose year',
                                    onTap: () => _chooseYear(
                                      currentYear:
                                          DateOnly.fromUtcEpochMilliseconds(
                                            anchor,
                                          ).year,
                                      currentMonth:
                                          DateOnly.fromUtcEpochMilliseconds(
                                            anchor,
                                          ).month,
                                      firstTransaction: firstTransaction,
                                      today: today,
                                    ),
                                  ),
                                ],
                              )
                            : _PeriodPickerButton(
                                actionKey: const ValueKey(
                                  'simple-report-year-picker',
                                ),
                                label: DateOnly.fromUtcEpochMilliseconds(
                                  anchor,
                                ).year.toString(),
                                tooltip: 'Choose year',
                                onTap: () => _chooseYear(
                                  currentYear:
                                      DateOnly.fromUtcEpochMilliseconds(
                                        anchor,
                                      ).year,
                                  currentMonth:
                                      DateOnly.fromUtcEpochMilliseconds(
                                        anchor,
                                      ).month,
                                  firstTransaction: firstTransaction,
                                  today: today,
                                ),
                              ),
                      ),
                    ),
                    SizedBox(
                      width: AppSpacing.touchTarget,
                      height: AppSpacing.touchTarget,
                      child: IconButton(
                        tooltip: 'Next ${_period.name}',
                        onPressed:
                            SimpleReportPeriodRange.canAdvance(
                              _period,
                              anchor,
                              today,
                            )
                            ? () => setState(
                                () => _anchor =
                                    _period == SimpleReportPeriod.month
                                    ? SimpleReportPeriodRange.shiftMonth(
                                        anchor,
                                        1,
                                      )
                                    : SimpleReportPeriodRange.shiftYear(
                                        anchor,
                                        1,
                                      ),
                              )
                            : null,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ),
                  ],
                ),
            ],
            const SizedBox(height: AppSpacing.sm),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    switch (_period) {
                      SimpleReportPeriod.month => 'Expenses this month',
                      SimpleReportPeriod.year =>
                        'Expenses in ${DateOnly.fromUtcEpochMilliseconds(anchor).year}',
                      SimpleReportPeriod.allTime => 'Expenses, all time',
                    },
                    style: AppTypography.metadata.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  AmountText(
                    hidden
                        ? hiddenAmountMask
                        : MoneyFormatter.formatPaise(data.expense),
                    style: AppTypography.balance,
                    softWrap: false,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Divider(color: scheme.outlineVariant),
                  Row(
                    children: [
                      Expanded(
                        child: _SummaryAmount(
                          label: 'Income',
                          amount: data.income,
                          color: scheme.positiveText,
                          hidden: hidden,
                        ),
                      ),
                      Expanded(
                        child: _SummaryAmount(
                          label: 'Balance',
                          amount: data.net,
                          color: data.net < 0
                              ? scheme.negativeText
                              : scheme.positiveText,
                          hidden: hidden,
                          signed: true,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Balance = Income − Expenses.$previousMonthCaption',
                    style: AppTypography.metadata.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (data.isEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'No transactions in this period.',
                      style: AppTypography.supporting.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (calendar != null) ...[
              _SimpleDayCalendar(
                calendar: calendar,
                hidden: hidden,
                onSelect: (day) => _showTransactions(
                  title: _dayLabel(day.date),
                  subtitle:
                      '${day.count} ${day.count == 1 ? 'transaction' : 'transactions'} · largest first',
                  transactions: day.transactions,
                  hidden: hidden,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _SimpleWeekTable(
                calendar: calendar,
                hidden: hidden,
                onSelect: (week) {
                  final transactions = data.transactions
                      .where(
                        (item) =>
                            item.transaction.transactionDate >= week.fromDate &&
                            item.transaction.transactionDate <=
                                week.throughDate,
                      )
                      .toList();
                  _showTransactions(
                    title: week.label(calendar.month),
                    subtitle:
                        '${transactions.length} ${transactions.length == 1 ? 'transaction' : 'transactions'} · largest first',
                    transactions: transactions,
                    hidden: hidden,
                  );
                },
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Spending by category',
                    style: AppTypography.sectionTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                SizedBox(
                  width: 172,
                  child: AppSegmentedControl<String>(
                    options: const [
                      SegmentOption(value: 'expense', label: 'Spending'),
                      SegmentOption(value: 'income', label: 'Income'),
                    ],
                    selected: _categoryIncome ? 'income' : 'expense',
                    onChanged: (type) =>
                        setState(() => _categoryIncome = type == 'income'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _SimpleCategoryTable(
              data: categoryData,
              hidden: hidden,
              income: _categoryIncome,
              onOpen: (category) {
                final type = _categoryIncome ? 'income' : 'expense';
                final transactions = data.transactions
                    .where(
                      (item) =>
                          item.transaction.type == type &&
                          item.categoryName == category.name,
                    )
                    .toList();
                _showTransactions(
                  title: category.name,
                  subtitle:
                      '${transactions.length} ${transactions.length == 1 ? 'transaction' : 'transactions'} · ${_periodLabel(_period, anchor)}',
                  transactions: transactions,
                  hidden: hidden,
                );
              },
            ),
            const SizedBox(height: AppSpacing.md),
            TextButton(
              onPressed: () =>
                  ref.read(reportsViewModeProvider.notifier).set('detailed'),
              child: const Text('Switch to detailed view'),
            ),
          ],
        );
      },
    );
  }
}

class _PeriodPickerButton extends StatelessWidget {
  const _PeriodPickerButton({
    required this.label,
    required this.tooltip,
    required this.onTap,
    required this.actionKey,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final Key actionKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: InkWell(
          key: actionKey,
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.touchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: AppTypography.sectionTitle),
                  Icon(
                    Icons.arrow_drop_down_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SimpleDayCalendar extends StatelessWidget {
  const _SimpleDayCalendar({
    required this.calendar,
    required this.hidden,
    required this.onSelect,
  });

  final SimpleReportCalendar calendar;
  final bool hidden;
  final ValueChanged<SimpleReportCalendarDay> onSelect;

  @override
  Widget build(BuildContext context) {
    const weekdays = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
    final scheme = Theme.of(context).colorScheme;
    final maxExpense = calendar.cells
        .whereType<SimpleReportCalendarDay>()
        .fold<int>(0, (max, day) => day.expense > max ? day.expense : max);

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Day by day', style: AppTypography.sectionTitle),
                ),
                Flexible(
                  child: Text(
                    'Tap a day to see transactions',
                    style: AppTypography.metadata.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              for (final weekday in weekdays)
                Expanded(
                  child: Center(
                    child: Text(
                      weekday,
                      style: AppTypography.metadata.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          GridView.builder(
            key: const ValueKey('simple-report-day-calendar'),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: calendar.cells.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisExtent: 52,
            ),
            itemBuilder: (context, index) {
              final day = calendar.cells[index];
              if (day == null) return const SizedBox.shrink();
              final intensity = maxExpense == 0
                  ? 0.0
                  : (day.expense / maxExpense).clamp(0.0, 1.0).toDouble();
              final background = day.isFuture
                  ? scheme.surfaceContainerLowest
                  : Color.alphaBlend(
                      scheme.negativeText.withValues(
                        alpha: day.expense == 0 ? 0 : .08 + intensity * .20,
                      ),
                      scheme.surfaceContainerLow,
                    );
              final label =
                  '${_dayLabel(day.date)}${day.isFuture ? ', upcoming' : ', ${day.count} transactions'}';

              return Padding(
                padding: const EdgeInsets.all(2),
                child: Tooltip(
                  message: label,
                  child: Semantics(
                    button: !day.isFuture,
                    label: label,
                    child: InkWell(
                      key: ValueKey('simple-report-day-${day.date}'),
                      onTap: day.isFuture ? null : () => onSelect(day),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      child: Container(
                        padding: const EdgeInsets.all(AppSpacing.xs),
                        decoration: BoxDecoration(
                          color: background,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          border: day.isToday
                              ? Border.all(color: scheme.primary, width: 2)
                              : null,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  DateOnly.fromUtcEpochMilliseconds(
                                    day.date,
                                  ).day.toString(),
                                  style: AppTypography.metadata.copyWith(
                                    color: day.isFuture
                                        ? scheme.onSurfaceVariant
                                        : scheme.onSurface,
                                  ),
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                                if (day.income > 0)
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: scheme.positiveText,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.pill,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (day.expense > 0)
                              AmountText(
                                hidden
                                    ? hiddenAmountMask
                                    : compactRupees(day.expense),
                                style: AppTypography.metadata.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                                color: scheme.negativeText,
                                softWrap: false,
                              )
                            else
                              const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.xs),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                _CalendarLegend(
                  color: scheme.negativeText,
                  label: 'Expenses (darker = more)',
                  square: true,
                ),
                _CalendarLegend(color: scheme.positiveText, label: 'Income'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CalendarLegend extends StatelessWidget {
  const _CalendarLegend({
    required this.color,
    required this.label,
    this.square = false,
  });

  final Color color;
  final String label;
  final bool square;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: square ? 10 : 7,
        height: square ? 10 : 7,
        decoration: BoxDecoration(
          color: color.withValues(alpha: square ? .28 : 1),
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
      ),
      const SizedBox(width: AppSpacing.xs),
      Text(
        label,
        style: AppTypography.metadata.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );
}

class _SimpleWeekTable extends StatelessWidget {
  const _SimpleWeekTable({
    required this.calendar,
    required this.hidden,
    required this.onSelect,
  });

  final SimpleReportCalendar calendar;
  final bool hidden;
  final ValueChanged<SimpleReportWeek> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final income = calendar.weeks.fold<int>(
      0,
      (sum, week) => sum + week.income,
    );
    final expense = calendar.weeks.fold<int>(
      0,
      (sum, week) => sum + week.expense,
    );
    final headerStyle = AppTypography.metadata.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Week by week',
                    style: AppTypography.sectionTitle,
                  ),
                ),
                Flexible(
                  child: Text(
                    'Tap a week to see transactions',
                    style: headerStyle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: _WeekTableRow(
              label: 'Week',
              income: 'Income',
              expense: 'Expenses',
              balance: 'Balance',
              headerStyle: headerStyle,
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          for (final (index, week) in calendar.weeks.indexed) ...[
            if (index > 0) Divider(height: 1, color: scheme.outlineVariant),
            InkWell(
              key: ValueKey('simple-report-week-${week.firstDay}'),
              onTap: week.isFuture ? null : () => onSelect(week),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.sm,
                ),
                child: _WeekTableRow(
                  label: week.label(calendar.month),
                  tag: week.isCurrent ? 'This week' : null,
                  income: _weekAmount(
                    week.income,
                    hidden,
                    future: week.isFuture,
                  ),
                  expense: _weekAmount(
                    week.expense,
                    hidden,
                    future: week.isFuture,
                  ),
                  balance: _weekAmount(
                    week.balance,
                    hidden,
                    signed: true,
                    future: week.isFuture,
                  ),
                  incomeColor: scheme.positiveText,
                  expenseColor: scheme.negativeText,
                  balanceColor: week.balance < 0
                      ? scheme.negativeText
                      : scheme.positiveText,
                  labelStyle: AppTypography.metadata.copyWith(
                    color: week.isFuture
                        ? scheme.onSurfaceVariant
                        : scheme.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                  tagStyle: AppTypography.metadata.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                  isFuture: week.isFuture,
                ),
              ),
            ),
          ],
          Divider(color: scheme.outlineVariant),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xs,
            ),
            child: _WeekTableRow(
              label: 'Total',
              income: hidden
                  ? hiddenAmountMask
                  : MoneyFormatter.formatPaise(income),
              expense: hidden
                  ? hiddenAmountMask
                  : MoneyFormatter.formatPaise(expense),
              balance: hidden
                  ? hiddenAmountMask
                  : _signedAmount(income - expense),
              labelStyle: AppTypography.fieldValue.copyWith(
                fontWeight: FontWeight.w700,
              ),
              incomeColor: scheme.positiveText,
              expenseColor: scheme.negativeText,
              balanceColor: income - expense < 0
                  ? scheme.negativeText
                  : scheme.positiveText,
              amountStyle: AppTypography.metadata.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekTableRow extends StatelessWidget {
  const _WeekTableRow({
    required this.label,
    required this.income,
    required this.expense,
    required this.balance,
    this.tag,
    this.headerStyle,
    this.labelStyle,
    this.tagStyle,
    this.incomeColor,
    this.expenseColor,
    this.balanceColor,
    this.amountStyle,
    this.isFuture = false,
  });

  final String label;
  final String income;
  final String expense;
  final String balance;
  final String? tag;
  final TextStyle? headerStyle;
  final TextStyle? labelStyle;
  final TextStyle? tagStyle;
  final Color? incomeColor;
  final Color? expenseColor;
  final Color? balanceColor;
  final TextStyle? amountStyle;
  final bool isFuture;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final effectiveAmountStyle = amountStyle ?? AppTypography.metadata;
    return Row(
      children: [
        SizedBox(
          width: 76,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style:
                    labelStyle ??
                    headerStyle ??
                    AppTypography.metadata.copyWith(color: scheme.onSurface),
              ),
              if (tag != null)
                Text(
                  tag!,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: tagStyle,
                ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        _WeekAmountCell(
          value: income,
          color: incomeColor,
          style: effectiveAmountStyle,
          headerStyle: headerStyle,
          isFuture: isFuture,
        ),
        const SizedBox(width: AppSpacing.xs),
        _WeekAmountCell(
          value: expense,
          color: expenseColor,
          style: effectiveAmountStyle,
          headerStyle: headerStyle,
          isFuture: isFuture,
        ),
        const SizedBox(width: AppSpacing.xs),
        _WeekAmountCell(
          value: balance,
          color: balanceColor,
          style: effectiveAmountStyle,
          headerStyle: headerStyle,
          isFuture: isFuture,
          bold: balanceColor != null,
        ),
      ],
    );
  }
}

class _WeekAmountCell extends StatelessWidget {
  const _WeekAmountCell({
    required this.value,
    required this.style,
    required this.isFuture,
    this.color,
    this.headerStyle,
    this.bold = false,
  });

  final String value;
  final TextStyle style;
  final bool isFuture;
  final Color? color;
  final TextStyle? headerStyle;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Text(
        value,
        textAlign: TextAlign.end,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style:
            headerStyle ??
            style.copyWith(
              color: isFuture ? scheme.onSurfaceVariant : color,
              fontWeight: bold ? FontWeight.w700 : style.fontWeight,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
      ),
    );
  }
}

String _weekAmount(
  int value,
  bool hidden, {
  bool signed = false,
  bool future = false,
}) {
  if (future) return '–';
  if (hidden) return hiddenAmountMask;
  return signed ? _signedAmount(value) : MoneyFormatter.formatPaise(value);
}

String _signedAmount(int value) =>
    '${value < 0 ? '−' : '+'}${MoneyFormatter.formatPaise(value.abs())}';

class _MonthPickerSheet extends StatelessWidget {
  const _MonthPickerSheet({
    required this.year,
    required this.selectedMonth,
    required this.firstTransaction,
    required this.today,
  });

  final int year;
  final int selectedMonth;
  final int firstTransaction;
  final int today;

  @override
  Widget build(BuildContext context) {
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
    final firstDate = DateOnly.fromUtcEpochMilliseconds(firstTransaction);
    final todayDate = DateOnly.fromUtcEpochMilliseconds(today);
    final firstMonth = DateTime.utc(
      firstDate.year,
      firstDate.month,
      1,
    ).millisecondsSinceEpoch;
    final currentMonth = DateTime.utc(
      todayDate.year,
      todayDate.month,
      1,
    ).millisecondsSinceEpoch;
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .68,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.md,
          ),
          children: [
            const Text('Choose month', style: AppTypography.screenTitle),
            const SizedBox(height: AppSpacing.xs),
            Text(
              year.toString(),
              style: AppTypography.supporting.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            GridView.builder(
              key: const ValueKey('simple-report-month-picker-grid'),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: months.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisExtent: AppSpacing.touchTarget,
                crossAxisSpacing: AppSpacing.xs,
                mainAxisSpacing: AppSpacing.xs,
              ),
              itemBuilder: (context, index) {
                final month = index + 1;
                final monthStart = DateTime.utc(
                  year,
                  month,
                  1,
                ).millisecondsSinceEpoch;
                final enabled =
                    monthStart >= firstMonth && monthStart <= currentMonth;
                final selected = month == selectedMonth;
                return selected
                    ? FilledButton(
                        key: ValueKey('simple-report-month-option-$month'),
                        onPressed: enabled
                            ? () => Navigator.pop(context, month)
                            : null,
                        child: Text(months[index]),
                      )
                    : OutlinedButton(
                        key: ValueKey('simple-report-month-option-$month'),
                        onPressed: enabled
                            ? () => Navigator.pop(context, month)
                            : null,
                        child: Text(months[index]),
                      );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _YearPickerSheet extends StatelessWidget {
  const _YearPickerSheet({
    required this.selectedYear,
    required this.firstYear,
    required this.lastYear,
  });

  final int selectedYear;
  final int firstYear;
  final int lastYear;

  @override
  Widget build(BuildContext context) {
    final years = [for (var year = lastYear; year >= firstYear; year--) year];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .68,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.md,
            AppSpacing.md,
          ),
          children: [
            const Text('Choose year', style: AppTypography.screenTitle),
            const SizedBox(height: AppSpacing.md),
            GridView.builder(
              key: const ValueKey('simple-report-year-picker-grid'),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: years.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisExtent: AppSpacing.touchTarget,
                crossAxisSpacing: AppSpacing.xs,
                mainAxisSpacing: AppSpacing.xs,
              ),
              itemBuilder: (context, index) {
                final year = years[index];
                return year == selectedYear
                    ? FilledButton(
                        key: ValueKey('simple-report-year-option-$year'),
                        onPressed: () => Navigator.pop(context, year),
                        child: Text('$year'),
                      )
                    : OutlinedButton(
                        key: ValueKey('simple-report-year-option-$year'),
                        onPressed: () => Navigator.pop(context, year),
                        child: Text('$year'),
                      );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SimpleCategoryTable extends StatelessWidget {
  const _SimpleCategoryTable({
    required this.data,
    required this.hidden,
    required this.income,
    required this.onOpen,
  });

  final ReportData data;
  final bool hidden;
  final bool income;
  final ValueChanged<CategorySlice> onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final categories = data.categoryTable;
    final total = income ? data.income : data.expense;
    final count = categories.fold<int>(0, (sum, item) => sum + item.count);
    final amountColor = income ? scheme.positiveText : scheme.negativeText;
    final headerStyle = AppTypography.metadata.copyWith(
      color: scheme.onSurfaceVariant,
    );
    if (categories.isEmpty) {
      return AppCard(
        child: Text(
          income ? 'No income in this period.' : 'No spending in this period.',
          style: AppTypography.supporting.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.xs,
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(child: Text('Category', style: headerStyle)),
                const SizedBox(
                  width: _categoryColumnGap,
                  child: SizedBox.shrink(),
                ),
                SizedBox(
                  key: const ValueKey('simple-category-header-count'),
                  width: _categoryCountColumnWidth,
                  child: Text(
                    'Txns',
                    textAlign: TextAlign.end,
                    style: headerStyle,
                  ),
                ),
                const SizedBox(
                  width: _categoryColumnGap,
                  child: SizedBox.shrink(),
                ),
                SizedBox(
                  key: const ValueKey('simple-category-header-amount'),
                  width: _categoryAmountColumnWidth,
                  child: Text(
                    'Amount',
                    textAlign: TextAlign.end,
                    style: headerStyle,
                  ),
                ),
                const SizedBox(
                  width: _categoryColumnGap,
                  child: SizedBox.shrink(),
                ),
                SizedBox(
                  key: const ValueKey('simple-category-header-percent'),
                  width: _categoryPercentColumnWidth,
                  child: Text(
                    income ? 'Income %' : 'Expense %',
                    textAlign: TextAlign.end,
                    style: headerStyle,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          for (final (index, category) in categories.indexed) ...[
            if (index > 0) Divider(height: 1, color: scheme.outlineVariant),
            InkWell(
              key: ValueKey('simple-category-row-${category.name}'),
              onTap: () => onOpen(category),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: amountColor,
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Text(
                              category.name,
                              style: AppTypography.fieldValue,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(
                      width: _categoryColumnGap,
                      child: SizedBox.shrink(),
                    ),
                    SizedBox(
                      key: ValueKey('simple-category-count-${category.name}'),
                      width: _categoryCountColumnWidth,
                      child: Text(
                        '${category.count}',
                        textAlign: TextAlign.end,
                        style: AppTypography.metadata.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                    const SizedBox(width: _categoryColumnGap),
                    SizedBox(
                      key: ValueKey('simple-category-amount-${category.name}'),
                      width: _categoryAmountColumnWidth,
                      height: AppSpacing.touchTarget - AppSpacing.xs,
                      child: Stack(
                        alignment: Alignment.centerRight,
                        children: [
                          Align(
                            alignment: Alignment.centerRight,
                            child: FractionallySizedBox(
                              widthFactor: total == 0
                                  ? 0
                                  : (category.amount / total)
                                        .clamp(0.0, 1.0)
                                        .toDouble(),
                              heightFactor: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: amountColor.withValues(alpha: .12),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.sm,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: const EdgeInsets.only(
                                right: AppSpacing.xs,
                              ),
                              child: AmountText(
                                hidden
                                    ? hiddenAmountMask
                                    : MoneyFormatter.formatPaise(
                                        category.amount,
                                      ),
                                style: AppTypography.transactionAmount,
                                color: amountColor,
                                softWrap: false,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: _categoryColumnGap),
                    SizedBox(
                      width: _categoryPercentColumnWidth,
                      child: Text(
                        total == 0
                            ? '0%'
                            : '${(category.amount * 100 / total).round()}%',
                        textAlign: TextAlign.end,
                        style: AppTypography.metadata.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          Divider(color: scheme.outlineVariant),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'All categories',
                    style: AppTypography.fieldValue,
                  ),
                ),
                const SizedBox(width: _categoryColumnGap),
                SizedBox(
                  key: const ValueKey('simple-category-total-count'),
                  width: _categoryCountColumnWidth,
                  child: Text(
                    '$count',
                    textAlign: TextAlign.end,
                    style: AppTypography.metadata.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: _categoryColumnGap),
                SizedBox(
                  key: const ValueKey('simple-category-total-amount'),
                  width: _categoryAmountColumnWidth,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xs),
                      child: AmountText(
                        hidden
                            ? hiddenAmountMask
                            : MoneyFormatter.formatPaise(total),
                        style: AppTypography.transactionAmount,
                        color: amountColor,
                        softWrap: false,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: _categoryColumnGap),
                SizedBox(
                  key: const ValueKey('simple-category-total-percent'),
                  width: _categoryPercentColumnWidth,
                  child: Text(
                    '100%',
                    textAlign: TextAlign.end,
                    style: AppTypography.metadata.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
            ),
            child: Text(
              'Every category is listed, even tiny ones. Tap a row to see its transactions.',
              style: AppTypography.metadata.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryAmount extends StatelessWidget {
  const _SummaryAmount({
    required this.label,
    required this.amount,
    required this.color,
    required this.hidden,
    this.signed = false,
  });

  final String label;
  final int amount;
  final Color color;
  final bool hidden;
  final bool signed;

  @override
  Widget build(BuildContext context) {
    final formatted = MoneyFormatter.formatPaise(amount.abs());
    final value = signed ? '${amount < 0 ? '−' : '+'}$formatted' : formatted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.metadata.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        AmountText(
          hidden ? hiddenAmountMask : value,
          color: color,
          style: AppTypography.transactionAmount,
          softWrap: false,
        ),
      ],
    );
  }
}

String _monthYear(int timestamp) {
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
  final date = DateOnly.fromUtcEpochMilliseconds(timestamp);
  return '${months[date.month - 1]} ${date.year}';
}

String _monthName(int month) => const [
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
][month - 1];

String _dayLabel(int timestamp) {
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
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
  final date = DateOnly.fromUtcEpochMilliseconds(timestamp);
  final weekday = DateTime.utc(date.year, date.month, date.day).weekday - 1;
  return '${weekdays[weekday]} ${date.day} ${months[date.month - 1]}';
}

String _periodLabel(SimpleReportPeriod period, int anchor) => switch (period) {
  SimpleReportPeriod.month => _monthYear(anchor),
  SimpleReportPeriod.year => DateOnly.fromUtcEpochMilliseconds(
    anchor,
  ).year.toString(),
  SimpleReportPeriod.allTime => 'All time',
};
