import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_theme.dart';
import '../../../app/app_widgets.dart';
import '../../../app/date_range_chooser.dart';
import '../../../app/privacy_state.dart';
import '../../../core/database/app_database.dart';
import '../../../core/formatting/date_timestamp.dart';
import '../../../core/formatting/money_formatter.dart';
import '../../../core/time/day_range.dart';
import '../../../core/time/today_provider.dart';
import '../../accounts/accounts_providers.dart';
import '../data/transactions_repository.dart';
import '../transactions_providers.dart';
import 'transaction_copy_actions.dart';

/// History as a full page, opened from Home and from Reports drill-downs.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({
    this.accountId,
    this.category,
    this.type,
    this.from,
    this.through,
    super.key,
  });

  final String? accountId;
  final String? category;
  final String? type;
  final int? from;
  final int? through;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('History')),
    body: HistoryPage(
      initialAccountId: accountId,
      initialCategory: category,
      initialType: type,
      initialRange: from != null && through != null && from! <= through!
          ? DayRange(from!, through!)
          : null,
    ),
    floatingActionButton: AddTransactionFab(
      onPressed: () => context.push(
        accountId == null
            ? '/transaction/new'
            : '/transaction/new?accountId=$accountId',
      ),
    ),
  );
}

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({
    this.initialAccountId,
    this.initialCategory,
    this.initialType,
    this.initialRange,
    super.key,
  });

  final String? initialAccountId;
  final String? initialCategory;
  final String? initialType;

  /// Shows this range instead of a single month.
  final DayRange? initialRange;

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  final _search = TextEditingController();
  final _scrollController = ScrollController();
  final Map<int, GlobalKey> _dayKeys = {};
  late String? _accountId = widget.initialAccountId;
  late String? _category = widget.initialCategory;
  late String? _type = widget.initialType;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  late DayRange? _range = widget.initialRange;
  bool _showTop = false;
  static const _months = [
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

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final show =
        _scrollController.offset >
        _scrollController.position.viewportDimension * 1.5;
    if (show != _showTop && mounted) setState(() => _showTop = show);
  }

  @override
  void dispose() {
    _search.dispose();
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  int _day(DateTime date) => DateOnly.toUtcEpochMilliseconds(date);
  bool get _hasFilters =>
      _range != null ||
      _accountId != null ||
      _category != null ||
      _type != null ||
      _search.text.trim().isNotEmpty;

  void _clearFilters(int today) {
    final date = DateOnly.fromUtcEpochMilliseconds(today);
    setState(() {
      _month = DateTime(date.year, date.month);
      _range = null;
      _accountId = null;
      _category = null;
      _type = null;
      _search.clear();
    });
  }

  Future<void> _openFilters({
    required List<AccountRow> accounts,
    required List<String> categories,
  }) async {
    var selectedAccount = _accountId;
    var selectedCategory = _category;
    var selectedRange = _range;
    final today = ref.read(todayProvider);
    final result = await showModalBottomSheet<(String?, String?, DayRange?)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Filter transactions',
                  style: AppTypography.screenTitle,
                ),
                const SizedBox(height: AppSpacing.md),
                const Text('Date range', style: AppTypography.sectionTitle),
                const SizedBox(height: AppSpacing.sm),
                DateRangeChooser(
                  value: selectedRange,
                  today: today,
                  noneLabel: 'Month by month',
                  onChanged: (range) =>
                      setSheetState(() => selectedRange = range),
                ),
                const SizedBox(height: AppSpacing.md),
                const Text('Account', style: AppTypography.sectionTitle),
                const SizedBox(height: AppSpacing.sm),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        _FilterOption(
                          label: 'All Accounts',
                          selected: selectedAccount == null,
                          onTap: () =>
                              setSheetState(() => selectedAccount = null),
                        ),
                        for (final account in accounts)
                          _FilterOption(
                            label: account.name,
                            selected: selectedAccount == account.id,
                            onTap: () => setSheetState(
                              () => selectedAccount = account.id,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                const Text('Category', style: AppTypography.sectionTitle),
                const SizedBox(height: AppSpacing.sm),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        _FilterOption(
                          label: 'All Categories',
                          selected: selectedCategory == null,
                          onTap: () =>
                              setSheetState(() => selectedCategory = null),
                        ),
                        for (final category in categories)
                          _FilterOption(
                            label: category,
                            selected: selectedCategory == category,
                            onTap: () => setSheetState(
                              () => selectedCategory = category,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => setSheetState(() {
                          selectedAccount = null;
                          selectedCategory = null;
                          selectedRange = null;
                        }),
                        child: const Text('Clear'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(sheetContext, (
                          selectedAccount,
                          selectedCategory,
                          selectedRange,
                        )),
                        child: const Text('Apply'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _accountId = result.$1;
      _category = result.$2;
      _range = result.$3;
    });
  }

  Future<void> _openMonthPicker(List<TransactionHistoryItem> items) async {
    final today = DateOnly.fromUtcEpochMilliseconds(ref.read(todayProvider));
    final dates = items
        .map(
          (item) => DateOnly.fromUtcEpochMilliseconds(
            item.transaction.transactionDate,
          ),
        )
        .toList();
    final firstDate = dates.isEmpty
        ? DateTime(2000)
        : dates.reduce((a, b) => a.isBefore(b) ? a : b);
    final latest = dates.isEmpty
        ? today
        : dates.reduce((a, b) => a.isAfter(b) ? a : b);
    final lastDate = latest.isAfter(today) ? latest : today;
    var year = _month.year.clamp(firstDate.year, lastDate.year).toInt();
    final result = await showModalBottomSheet<(DateTime, bool)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Choose month', style: AppTypography.sectionTitle),
                DropdownButton<int>(
                  value: year.clamp(firstDate.year, lastDate.year).toInt(),
                  isExpanded: true,
                  items: [
                    for (var y = firstDate.year; y <= lastDate.year; y++)
                      DropdownMenuItem(value: y, child: Text('$y')),
                  ],
                  onChanged: (value) {
                    if (value != null) setSheetState(() => year = value);
                  },
                ),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: AppSpacing.xs,
                  crossAxisSpacing: AppSpacing.xs,
                  childAspectRatio: 2.3,
                  children: [
                    for (var m = 1; m <= 12; m++)
                      OutlinedButton(
                        key: ValueKey('history-month-$year-$m'),
                        onPressed: () => Navigator.pop(sheetContext, (
                          DateTime(year, m),
                          false,
                        )),
                        child: Text(_months[m - 1].substring(0, 3)),
                      ),
                  ],
                ),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: sheetContext,
                        initialDate: _month.isBefore(firstDate)
                            ? firstDate
                            : _month.isAfter(lastDate)
                            ? lastDate
                            : _month,
                        firstDate: firstDate,
                        lastDate: lastDate,
                        helpText: 'Jump to date',
                      );
                      if (picked != null && sheetContext.mounted) {
                        Navigator.pop(sheetContext, (picked, true));
                      }
                    },
                    icon: const Icon(Icons.event_rounded),
                    label: const Text('Jump to date'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    if (result.$2) {
      _jumpToDate(result.$1, items);
    } else {
      setState(() {
        _month = DateTime(result.$1.year, result.$1.month);
        _range = null;
      });
    }
  }

  void _jumpToDate(DateTime date, List<TransactionHistoryItem> items) {
    final target = _day(date);
    final days =
        items
            .map(
              (item) => _day(
                DateOnly.fromUtcEpochMilliseconds(
                  item.transaction.transactionDate,
                ),
              ),
            )
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    if (days.isEmpty) {
      setState(() {
        _month = DateTime(date.year, date.month);
        _range = null;
      });
      return;
    }
    final earlier = days.where((day) => day <= target).toList();
    final selected = earlier.isEmpty ? days.last : earlier.first;
    final selectedDate = DateOnly.fromUtcEpochMilliseconds(selected);
    setState(() {
      _month = DateTime(selectedDate.year, selectedDate.month);
      _range = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _dayKeys[selected]?.currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOut,
          alignment: .05,
        );
      }
    });
  }

  String _dayLabel(int day, int today) {
    if (day == today) return '${DateOnly.format(day)} (Today)';
    if (day == today - Duration.millisecondsPerDay) {
      return '${DateOnly.format(day)} (Yesterday)';
    }
    return DateOnly.format(day);
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(
      transactionHistoryProvider(const TransactionHistoryFilter()),
    );
    final accountsAsync = ref.watch(allAccountsProvider);
    final scheme = Theme.of(context).colorScheme;
    final range = _range;
    final monthFrom = _day(DateTime(_month.year, _month.month));
    final monthThrough = _day(
      DateTime(_month.year, _month.month + 1).subtract(const Duration(days: 1)),
    );
    final from = range?.from ?? monthFrom;
    final through = range?.through ?? monthThrough;
    final monthLabel = '${_months[_month.month - 1]} ${_month.year}';
    final today = ref.watch(todayProvider);
    final hidden = ref.watch(amountsHiddenProvider);

    return history.when(
      loading: () => const _HistoryShimmer(),
      error: (error, stack) => Center(
        child: TextButton(
          onPressed: () => ref.invalidate(
            transactionHistoryProvider(const TransactionHistoryFilter()),
          ),
          child: const Text('Could not load history. Retry'),
        ),
      ),
      data: (items) {
        final monthItems = items
            .where(
              (item) =>
                  item.transaction.transactionDate >= monthFrom &&
                  item.transaction.transactionDate <= monthThrough,
            )
            .toList();
        final timeScopedCount = items
            .where(
              (item) =>
                  item.transaction.transactionDate >= from &&
                  item.transaction.transactionDate <= through,
            )
            .length;
        var income = 0, expense = 0, scheduledCount = 0;
        for (final item in monthItems) {
          if (isScheduledDate(item.transaction.transactionDate, today)) {
            scheduledCount++;
          } else if (item.transaction.type == 'income') {
            income += item.transaction.amountPaise;
          } else {
            expense += item.transaction.amountPaise;
          }
        }
        final query = _search.text.trim().toLowerCase();
        final filtered = items.where((item) {
          final t = item.transaction;
          if (t.transactionDate < from || t.transactionDate > through) {
            return false;
          }
          if (_accountId != null && t.accountId != _accountId) return false;
          if (_category != null && item.categoryName != _category) return false;
          if (_type != null && t.type != _type) return false;
          if (query.isNotEmpty) {
            final text =
                '${t.note ?? ''} ${item.accountName} ${item.categoryName} ${MoneyFormatter.formatPaise(t.amountPaise)} ${t.amountPaise}'
                    .toLowerCase();
            if (!text.contains(query)) return false;
          }
          return true;
        }).toList();
        final groups = <int, List<TransactionHistoryItem>>{};
        for (final item in filtered) {
          final day = _day(
            DateOnly.fromUtcEpochMilliseconds(item.transaction.transactionDate),
          );
          groups.putIfAbsent(day, () => []).add(item);
        }
        final categories =
            items.map((item) => item.categoryName).toSet().toList()..sort();
        final accounts = accountsAsync.valueOrNull ?? const <AccountRow>[];
        final accountName = accounts
            .where((a) => a.id == _accountId)
            .map((a) => a.name)
            .firstOrNull;
        _dayKeys.removeWhere((day, key) => !groups.containsKey(day));
        for (final day in groups.keys) {
          _dayKeys.putIfAbsent(day, () => GlobalKey());
        }

        return Stack(
          children: [
            CustomScrollView(
              key: const ValueKey('history-scroll-view'),
              controller: _scrollController,
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.sm,
                      AppSpacing.md,
                      AppSpacing.sm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                range == null ? 'Monthly overview' : 'Overview',
                                style: AppTypography.sectionTitle,
                              ),
                            ),
                            if (range != null)
                              Flexible(
                                flex: 3,
                                child: _RangePill(
                                  label: range.label,
                                  onClear: () => setState(() => _range = null),
                                ),
                              )
                            else
                              _MonthPill(
                                label: monthLabel,
                                onTap: () => _openMonthPicker(items),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          children: [
                            Expanded(
                              child: _SummaryCard(
                                key: const ValueKey('history-income-summary'),
                                label: 'Income',
                                amount: income,
                                total: income + expense,
                                income: income,
                                isExpense: false,
                                color: scheme.positiveText,
                                hidden: hidden,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: _SummaryCard(
                                key: const ValueKey('history-expense-summary'),
                                label: 'Expenses',
                                amount: expense,
                                total: income + expense,
                                income: income,
                                isExpense: true,
                                color: scheme.negativeText,
                                hidden: hidden,
                              ),
                            ),
                          ],
                        ),
                        if (scheduledCount > 0) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            '$scheduledCount scheduled · counted on their dates',
                            style: AppTypography.supporting.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (_hasFilters) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'Showing ${filtered.length} of $timeScopedCount transactions',
                            style: AppTypography.metadata.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                SliverAppBar(
                  floating: true,
                  snap: true,
                  pinned: false,
                  automaticallyImplyLeading: false,
                  toolbarHeight: 174,
                  titleSpacing: 0,
                  backgroundColor: scheme.surface,
                  surfaceTintColor: scheme.surface,
                  elevation: 0,
                  title: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Search note, Account or amount',
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              size: 19,
                            ),
                            suffixIcon: query.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Clear search',
                                    onPressed: () {
                                      _search.clear();
                                      setState(() {});
                                    },
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey('history-open-filters'),
                                onPressed: accountsAsync.when(
                                  data: (rows) =>
                                      () => _openFilters(
                                        accounts: rows,
                                        categories: categories,
                                      ),
                                  loading: () => null,
                                  error: (error, stack) => null,
                                ),
                                icon: const Icon(Icons.tune_rounded, size: 17),
                                label: const Text('Filter'),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            IconButton.filledTonal(
                              tooltip: 'Open Trash',
                              onPressed: () =>
                                  context.push('/transactions/trash'),
                              icon: const Icon(Icons.delete_outline_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        _TypeSegment(
                          value: _type,
                          onChanged: (value) => setState(() => _type = value),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_range != null ||
                    _accountId != null ||
                    _category != null ||
                    _type != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.xs,
                        AppSpacing.md,
                        AppSpacing.xs,
                      ),
                      child: Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          if (range != null)
                            _SelectedFilterChip(
                              label: range.label,
                              onRemove: () => setState(() => _range = null),
                            ),
                          if (_accountId != null)
                            _SelectedFilterChip(
                              label: accountName ?? 'Account',
                              onRemove: () => setState(() => _accountId = null),
                            ),
                          if (_category != null)
                            _SelectedFilterChip(
                              label: _category!,
                              onRemove: () => setState(() => _category = null),
                            ),
                          if (_type != null)
                            _SelectedFilterChip(
                              label: _type == 'income' ? 'Income' : 'Expense',
                              onRemove: () => setState(() => _type = null),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (filtered.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: items.isEmpty && !_hasFilters
                        ? EmptyState(
                            title: 'No transactions yet',
                            message: 'Start tracking your income and expenses.',
                            icon: Icons.receipt_long_rounded,
                            actionLabel: 'Add transaction',
                            onAction: () => context.push('/transaction/new'),
                          )
                        : EmptyState(
                            title: 'No matching transactions',
                            message: 'Try clearing your filters or search.',
                            icon: Icons.filter_alt_off_rounded,
                            actionLabel: 'Clear filters',
                            onAction: () => _clearFilters(today),
                          ),
                  ),
                if (filtered.isNotEmpty)
                  for (final entry in groups.entries)
                    SliverToBoxAdapter(
                      key: _dayKeys[entry.key],
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.xs,
                          AppSpacing.md,
                          AppSpacing.sm,
                        ),
                        child: _DayCard(
                          day: entry.key,
                          label: _dayLabel(entry.key, today),
                          items: entry.value,
                          hidden: hidden,
                          today: today,
                        ),
                      ),
                    ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: AppSpacing.xxl),
                ),
              ],
            ),
            if (_showTop)
              Positioned(
                left: 0,
                right: 0,
                bottom: AppSpacing.md,
                child: Center(
                  child: Material(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    elevation: 3,
                    child: InkWell(
                      key: const ValueKey('history-top-pill'),
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      onTap: () => _scrollController.animateTo(
                        0,
                        duration: const Duration(milliseconds: 400),
                        curve: Curves.easeOutCubic,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.arrow_upward_rounded,
                              size: 16,
                              color: scheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Text(
                              'Top',
                              style: AppTypography.metadata.copyWith(
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _MonthPill extends StatelessWidget {
  const _MonthPill({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Choose month',
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.calendar_month_rounded,
                  size: 17,
                  color: scheme.primary,
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  label,
                  style: AppTypography.fieldValue.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Icon(
                  Icons.expand_more_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RangePill extends StatelessWidget {
  const _RangePill({required this.label, required this.onClear});
  final String label;
  final VoidCallback onClear;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.only(left: AppSpacing.md),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.date_range_rounded, size: 16, color: scheme.primary),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.fieldValue.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Back to month view',
            onPressed: onClear,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.amount,
    required this.total,
    required this.income,
    required this.isExpense,
    required this.color,
    required this.hidden,
    super.key,
  });
  final String label;
  final int amount, total, income;
  final bool isExpense, hidden;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final progress = total == 0 || hidden || (isExpense && income == 0)
        ? 0.0
        : (amount / total).clamp(0.0, 1.0).toDouble();
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: AppTypography.metadata.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          AmountText(
            hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(amount),
            color: color,
          ),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              key: isExpense
                  ? const ValueKey('history-expense-progress')
                  : const ValueKey('history-income-progress'),
              value: progress,
              minHeight: 5,
              color: color,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({
    required this.day,
    required this.label,
    required this.items,
    required this.hidden,
    required this.today,
  });
  final int day;
  final String label;
  final List<TransactionHistoryItem> items;
  final bool hidden;
  final int today;
  @override
  Widget build(BuildContext context) {
    var net = 0;
    for (final item in items) {
      net += item.transaction.type == 'income'
          ? item.transaction.amountPaise
          : -item.transaction.amountPaise;
    }
    final color = net >= 0 ? AppColors.positive : AppColors.negative;
    final rupees = (net.abs() ~/ 100) * 100;
    final scheme = Theme.of(context).colorScheme;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.fieldValue.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              AmountText(
                hidden
                    ? hiddenAmountMask
                    : '${net >= 0 ? '+' : '-'}${MoneyFormatter.formatPaise(rupees)}',
                key: ValueKey('history-day-net-$day'),
                color: color,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Divider(height: 1, color: scheme.outlineVariant),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, color: scheme.outlineVariant),
            _HistoryTransactionRow(
              key: ValueKey('history-row-${items[i].transaction.id}'),
              item: items[i],
              hidden: hidden,
              scheduled: isScheduledDate(
                items[i].transaction.transactionDate,
                today,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HistoryTransactionRow extends ConsumerWidget {
  const _HistoryTransactionRow({
    required this.item,
    required this.hidden,
    required this.scheduled,
    super.key,
  });
  final TransactionHistoryItem item;
  final bool hidden;
  final bool scheduled;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final t = item.transaction;
    final income = t.type == 'income';
    return Material(
      color: scheme.surface.withValues(alpha: 0),
      child: InkWell(
        onTap: () => context.push('/transaction/${t.id}'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Row(
              children: [
                CategoryIconBadge(
                  iconKey: item.categoryIconKey,
                  categoryName: item.categoryName,
                  colorValue: item.categoryColorValue,
                  income: income,
                  size: 34,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.note?.isNotEmpty == true
                            ? t.note!
                            : item.categoryName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.fieldValue.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (scheduled) ...[
                            const ScheduledBadge(),
                            const SizedBox(width: AppSpacing.xs),
                          ],
                          if (t.recurringRuleId != null) ...[
                            Icon(
                              Icons.repeat_rounded,
                              size: 14,
                              semanticLabel: 'Recurring',
                              color: scheme.primary,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                          ],
                          Expanded(
                            child: Text(
                              '${item.categoryName} · ${item.accountName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.metadata.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                AmountText(
                  hidden
                      ? hiddenAmountMask
                      : '${income ? '+' : '-'}${MoneyFormatter.formatPaise(t.amountPaise ~/ 100 * 100)}',
                  color: income ? scheme.positiveText : scheme.negativeText,
                ),
                PopupMenuButton<String>(
                  tooltip: 'Transaction actions',
                  onSelected: (action) {
                    switch (action) {
                      case 'edit':
                        context.push('/transaction/${t.id}/edit');
                      case 'duplicate':
                        duplicateTransaction(
                          context,
                          ref,
                          transactionId: t.id,
                          accountId: t.accountId,
                        );
                      case 'copy':
                        copyTransactionAsNew(context, t.id);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'edit',
                      child: _MenuLabel(Icons.edit_outlined, 'Edit'),
                    ),
                    PopupMenuItem(
                      value: 'duplicate',
                      child: _MenuLabel(
                        Icons.control_point_duplicate_rounded,
                        'Duplicate',
                      ),
                    ),
                    PopupMenuItem(
                      value: 'copy',
                      child: _MenuLabel(
                        Icons.content_copy_rounded,
                        'Copy as new',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuLabel extends StatelessWidget {
  const _MenuLabel(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(
        icon,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      const SizedBox(width: AppSpacing.sm + 4),
      Text(label),
    ],
  );
}

class _TypeSegment extends StatelessWidget {
  const _TypeSegment({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final labels = <String?>[null, 'expense', 'income'];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          for (final option in labels)
            Expanded(
              child: _SegmentOption(
                label: option == null
                    ? 'All'
                    : option == 'expense'
                    ? 'Expense'
                    : 'Income',
                selected: value == option,
                onTap: () => onChanged(option),
              ),
            ),
        ],
      ),
    );
  }
}

class _SegmentOption extends StatelessWidget {
  const _SegmentOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    inMutuallyExclusiveGroup: true,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: selected
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        boxShadow: selected ? AppShadows.card : null,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        onTap: onTap,
        // With the selector's 3px padding the row is a full 48px tap target.
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.touchTarget - 6,
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AppTypography.fieldValue.copyWith(
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected
                  ? Theme.of(context).colorScheme.onPrimary
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    ),
  );
}

class _FilterOption extends StatelessWidget {
  const _FilterOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label, style: AppTypography.fieldValue),
    selected: selected,
    onSelected: (_) => onTap(),
    showCheckmark: true,
  );
}

class _SelectedFilterChip extends StatelessWidget {
  const _SelectedFilterChip({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => InputChip(
    label: Text(label, style: AppTypography.metadata),
    onDeleted: onRemove,
    deleteIcon: const Icon(Icons.close_rounded, size: 15),
  );
}

class _HistoryShimmer extends StatefulWidget {
  const _HistoryShimmer();

  @override
  State<_HistoryShimmer> createState() => _HistoryShimmerState();
}

class _HistoryShimmerState extends State<_HistoryShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) =>
          Opacity(opacity: .45 + (_controller.value * .35), child: child),
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Container(
            height: 38,
            width: 150,
            decoration: BoxDecoration(
              color: base,
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              for (var i = 0; i < 2; i++) ...[
                Expanded(
                  child: Container(
                    height: 88,
                    decoration: BoxDecoration(
                      color: base,
                      borderRadius: BorderRadius.circular(AppRadius.card),
                    ),
                  ),
                ),
                if (i == 0) const SizedBox(width: AppSpacing.sm),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          for (var i = 0; i < 6; i++) ...[
            Container(
              height: 66,
              decoration: BoxDecoration(
                color: base,
                borderRadius: BorderRadius.circular(AppRadius.card),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ),
    );
  }
}
