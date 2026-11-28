import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_theme.dart';
import '../../../app/app_widgets.dart';
import '../../../app/icon_resolvers.dart';
import '../../../core/database/app_database.dart';
import '../../../core/formatting/date_timestamp.dart';
import '../../../core/formatting/money_formatter.dart';
import '../../accounts/accounts_providers.dart';
import '../data/transactions_repository.dart';
import '../transactions_providers.dart';

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  final _search = TextEditingController();
  final _scrollController = ScrollController();
  final Map<int, GlobalKey> _dayCardKeys = {};
  String? _accountId;
  String? _category;
  String? _type;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _pendingJumpDate;
  bool _showTopButton = false;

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
    final position = _scrollController.position;
    final shouldShow = position.pixels > position.viewportDimension * 1.5;
    if (shouldShow != _showTopButton && mounted) {
      setState(() => _showTopButton = shouldShow);
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    _search.dispose();
    super.dispose();
  }

  int _day(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch;

  bool get _hasFilters =>
      _accountId != null ||
      _category != null ||
      _type != null ||
      _search.text.trim().isNotEmpty;

  Future<bool> _moveToTrash(TransactionHistoryItem item) async {
    // Capture the page-level messenger before awaiting the database write.
    // The Dismissible may be removed as soon as confirmDismiss returns true.
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(transactionsRepositoryProvider)
          .softDeleteTransaction(item.transaction.id);
      ref.invalidate(accountBalancePaiseProvider(item.transaction.accountId));
      if (!mounted || !messenger.mounted) return true;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Transaction moved to Trash'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              try {
                await ref
                    .read(transactionsRepositoryProvider)
                    .restoreTransaction(item.transaction.id);
                ref.invalidate(
                  accountBalancePaiseProvider(item.transaction.accountId),
                );
              } catch (_) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Could not restore transaction.'),
                    ),
                  );
                }
              }
            },
          ),
        ),
      );
      return true;
    } catch (_) {
      if (mounted && messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Could not move transaction to Trash. Try again.'),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _confirmTrash(TransactionHistoryItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Move to Trash?'),
        content: const Text(
          'You can restore this transaction later from Trash.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Move to Trash'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _moveToTrash(item);
  }

  Future<void> _openFilters({
    required List<AccountRow> accounts,
    required List<String> categories,
  }) async {
    var selectedAccount = _accountId;
    var selectedCategory = _category;
    final result = await showModalBottomSheet<(String?, String?)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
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
                        }),
                        child: const Text('Clear'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: PrimaryButton(
                        label: 'Apply',
                        onPressed: () => Navigator.pop(sheetContext, (
                          selectedAccount,
                          selectedCategory,
                        )),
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
    });
  }

  Future<void> _selectJumpDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _month.year == DateTime.now().year &&
              _month.month == DateTime.now().month
          ? DateTime.now()
          : DateTime(_month.year, _month.month, 1),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: 'Jump to date',
    );
    if (selected == null || !mounted) return;
    setState(() {
      _month = DateTime(selected.year, selected.month);
      _pendingJumpDate = selected;
    });
  }

  Future<void> _scrollToDay(
    int dayKey,
    List<int> dayKeys,
    Map<int, List<TransactionHistoryItem>> groups,
  ) async {
    if (!_scrollController.hasClients) return;
    final targetIndex = dayKeys.indexOf(dayKey);
    if (targetIndex < 0) return;
    final precedingExtent = dayKeys.take(targetIndex).fold<double>(
      0,
      (extent, key) => extent + 58 + (groups[key]!.length * 62) + 10,
    );
    final estimatedOffset = 350 + precedingExtent;
    var position = _scrollController.position;
    await _scrollController.animateTo(
      estimatedOffset.clamp(0.0, position.maxScrollExtent).toDouble(),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeInOut,
    );

    for (var attempt = 0; attempt < 8; attempt++) {
      final targetContext = _dayCardKeys[dayKey]?.currentContext;
      if (targetContext != null) {
        await Scrollable.ensureVisible(
          targetContext,
          alignment: 0.08,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
        );
        return;
      }
      final builtIndexes = <int>[
        for (var index = 0; index < dayKeys.length; index++)
          if (_dayCardKeys[dayKeys[index]]?.currentContext != null) index,
      ];
      if (builtIndexes.isEmpty) return;
      position = _scrollController.position;
      final direction = targetIndex > builtIndexes.last ? 1 : -1;
      final nextOffset = (_scrollController.offset +
              (position.viewportDimension * 0.8 * direction))
          .clamp(0.0, position.maxScrollExtent)
          .toDouble();
      if (nextOffset == _scrollController.offset) return;
      await _scrollController.animateTo(
        nextOffset,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(
      transactionHistoryProvider(const TransactionHistoryFilter()),
    );
    final accountsAsync = ref.watch(allAccountsProvider);
    final colors = Theme.of(context).colorScheme;
    final from = _day(DateTime(_month.year, _month.month));
    final through = _day(
      DateTime(_month.year, _month.month + 1).subtract(const Duration(days: 1)),
    );
    final monthLabel = '${_months[_month.month - 1]} ${_month.year}';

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
        final monthItems = items.where(
          (item) =>
              item.transaction.transactionDate >= from &&
              item.transaction.transactionDate <= through,
        );
        var income = 0;
        var expense = 0;
        for (final item in monthItems) {
          if (item.transaction.type == 'income') {
            income += item.transaction.amountPaise;
          } else {
            expense += item.transaction.amountPaise;
          }
        }

        final query = _search.text.trim().toLowerCase();
        final filtered = items.where((item) {
          final transaction = item.transaction;
          if (transaction.transactionDate < from ||
              transaction.transactionDate > through) {
            return false;
          }
          if (_accountId != null && transaction.accountId != _accountId) {
            return false;
          }
          if (_category != null && item.categoryName != _category) {
            return false;
          }
          if (_type != null && transaction.type != _type) return false;
          if (query.isNotEmpty) {
            final searchable =
                '${transaction.note ?? ''} ${item.accountName} '
                        '${item.categoryName} '
                        '${MoneyFormatter.formatPaise(transaction.amountPaise)} '
                        '${transaction.amountPaise}'
                    .toLowerCase();
            if (!searchable.contains(query)) return false;
          }
          return true;
        }).toList();

        final groups = <int, List<TransactionHistoryItem>>{};
        for (final item in filtered) {
          final dayKey = DateOnly.toUtcEpochMilliseconds(
            DateOnly.fromUtcEpochMilliseconds(
              item.transaction.transactionDate,
            ),
          );
          groups.putIfAbsent(dayKey, () => []).add(item);
        }
        final dayKeys = groups.keys.toList()
          ..sort((a, b) => b.compareTo(a));
        final categories =
            items.map((item) => item.categoryName).toSet().toList()..sort();
        final accountRows = accountsAsync.valueOrNull ?? const <AccountRow>[];
        final selectedAccountName = accountRows
            .where((account) => account.id == _accountId)
            .map((account) => account.name)
            .firstOrNull;

        final pendingJumpDate = _pendingJumpDate;
        if (pendingJumpDate != null &&
            pendingJumpDate.year == _month.year &&
            pendingJumpDate.month == _month.month) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _pendingJumpDate != pendingJumpDate) return;
            _pendingJumpDate = null;
            if (dayKeys.isEmpty) return;
            final target = DateOnly.toUtcEpochMilliseconds(pendingJumpDate);
            final targetKey =
                dayKeys.where((key) => key <= target).firstOrNull ??
                dayKeys.last;
            _scrollToDay(targetKey, dayKeys, groups);
          });
        }

        return Stack(
          children: [
            CustomScrollView(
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
                            const Expanded(
                              child: SectionHeader(title: 'Monthly overview'),
                            ),
                            _MonthPill(
                              label: monthLabel,
                              onTap: _selectJumpDate,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          children: [
                            Expanded(
                              child: _SummaryCard(
                                label: 'Income',
                                amount: income,
                                total: income + expense,
                                incomeBase: income,
                                color: AppColors.positive,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: _SummaryCard(
                                label: 'Expenses',
                                amount: expense,
                                total: income + expense,
                                incomeBase: income,
                                color: AppColors.negative,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                SliverAppBar(
                  floating: true,
                  snap: true,
                  pinned: false,
                  automaticallyImplyLeading: false,
                  toolbarHeight: 124,
                  titleSpacing: 0,
                  backgroundColor: colors.surface,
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
                              child: _TypeSegment(
                                value: _type,
                                onChanged: (value) =>
                                    setState(() => _type = value),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            IconButton.filledTonal(
                              tooltip: 'Account & Category filters',
                              onPressed: accountsAsync.when(
                                data: (rows) => () => _openFilters(
                                  accounts: rows,
                                  categories: categories,
                                ),
                                loading: () => null,
                                error: (error, stack) => null,
                              ),
                              icon: const Icon(Icons.tune_rounded),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            IconButton.filledTonal(
                              tooltip: 'Open Trash',
                              onPressed: () =>
                                  context.push('/transactions/trash'),
                              icon: const Icon(Icons.delete_outline_rounded),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (_accountId != null ||
                    _category != null ||
                    _type != null ||
                    _hasFilters)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.xs,
                        AppSpacing.md,
                        AppSpacing.sm,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_accountId != null ||
                              _category != null ||
                              _type != null)
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              children: [
                                if (_accountId != null)
                                  _SelectedFilterChip(
                                    label: selectedAccountName ?? 'Account',
                                    onRemove: () =>
                                        setState(() => _accountId = null),
                                  ),
                                if (_category != null)
                                  _SelectedFilterChip(
                                    label: _category!,
                                    onRemove: () =>
                                        setState(() => _category = null),
                                  ),
                                if (_type != null)
                                  _SelectedFilterChip(
                                    label: _type == 'income'
                                        ? 'Income'
                                        : 'Expense',
                                    onRemove: () =>
                                        setState(() => _type = null),
                                  ),
                              ],
                            ),
                          if (_hasFilters) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'Showing ${filtered.length} of ${items.where((item) => item.transaction.transactionDate >= from && item.transaction.transactionDate <= through).length} transactions',
                              style: AppTypography.metadata.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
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
                            message:
                                'Start tracking your income and expenses.',
                            icon: Icons.receipt_long_rounded,
                            actionLabel: 'Add transaction',
                            onAction: () =>
                                context.push('/transaction/new'),
                          )
                        : EmptyState(
                            title: 'No matching transactions',
                            message:
                                'Try clearing your filters or search.',
                            icon: Icons.filter_alt_off_rounded,
                            actionLabel: 'Clear filters',
                            onAction: () => setState(() {
                              _accountId = null;
                              _category = null;
                              _type = null;
                              _search.clear();
                            }),
                          ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.cardInset,
                      AppSpacing.xs,
                      AppSpacing.cardInset,
                      0,
                    ),
                    sliver: SliverList.builder(
                      itemCount: dayKeys.length,
                      itemBuilder: (context, index) {
                        final dayKey = dayKeys[index];
                        return Padding(
                          key: ValueKey('history-day-padding-$dayKey'),
                          padding: const EdgeInsets.only(
                            bottom: AppSpacing.cardGap,
                          ),
                          child: _DayCard(
                            key: _dayCardKeys.putIfAbsent(
                              dayKey,
                              () => GlobalKey(),
                            ),
                            dayKey: dayKey,
                            items: groups[dayKey]!,
                            onTap: (item) => context.push(
                              '/transaction/${item.transaction.id}',
                            ),
                            onEdit: (item) => context.push(
                              '/transaction/${item.transaction.id}/edit',
                            ),
                            onTrash: _confirmTrash,
                            onSwipeDelete: _moveToTrash,
                          ),
                        );
                      },
                    ),
                  ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: 100),
                ),
              ],
            ),
            if (_showTopButton)
              Positioned(
                left: 0,
                right: 0,
                bottom: AppSpacing.md,
                child: Center(
                  child: _TopPill(
                    onTap: () => _scrollController.animateTo(
                      0,
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.easeOutCubic,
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
      message: 'Jump to date',
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.touchTarget,
            ),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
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
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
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

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.amount,
    required this.total,
    required this.incomeBase,
    required this.color,
  });

  final String label;
  final int amount;
  final int total;
  final int incomeBase;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final progress = total == 0 || (label == 'Expenses' && incomeBase == 0)
        ? 0.0
        : (amount / total).clamp(0.0, 1.0);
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
          AmountText(MoneyFormatter.formatPaise(amount), color: color),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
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
        color: Theme.of(context).colorScheme.surface,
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
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 180),
    decoration: BoxDecoration(
      color: selected
          ? Theme.of(context).colorScheme.primary
          : Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      boxShadow: selected ? AppShadows.card : null,
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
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
  Widget build(BuildContext context) => CategoryChip(
    label: label,
    icon: Icons.label_outline_rounded,
    selected: selected,
    onTap: onTap,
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

String _formatWholeRupees(int amountPaise) {
  final wholeRupees = amountPaise.abs() ~/ 100;
  return MoneyFormatter.formatPaise(wholeRupees * 100);
}

class _DayCard extends StatelessWidget {
  const _DayCard({
    required this.dayKey,
    required this.items,
    required this.onTap,
    required this.onEdit,
    required this.onTrash,
    required this.onSwipeDelete,
    super.key,
  });

  final int dayKey;
  final List<TransactionHistoryItem> items;
  final ValueChanged<TransactionHistoryItem> onTap;
  final ValueChanged<TransactionHistoryItem> onEdit;
  final ValueChanged<TransactionHistoryItem> onTrash;
  final Future<bool> Function(TransactionHistoryItem) onSwipeDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final today = DateOnly.toUtcEpochMilliseconds(DateTime.now());
    final yesterday = today - const Duration(days: 1).inMilliseconds;
    final label = dayKey == today
        ? 'Today'
        : dayKey == yesterday
        ? 'Yesterday'
        : DateOnly.format(dayKey);
    final dayNet = items.fold<int>(
      0,
      (total, item) => total +
          (item.transaction.type == 'income'
              ? item.transaction.amountPaise
              : -item.transaction.amountPaise),
    );
    final netColor = dayNet >= 0 ? AppColors.positive : AppColors.negative;
    final netText = '${dayNet >= 0 ? '+' : '-'}${_formatWholeRupees(dayNet)}';

    return AppCard(
      key: ValueKey('history-day-card-$dayKey'),
      padding: EdgeInsets.zero,
      radius: AppRadius.card,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: scheme.surfaceContainerHighest,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: AppTypography.body.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  AmountText(
                    netText,
                    color: netColor,
                    style: AppTypography.body.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            for (var index = 0; index < items.length; index++) ...[
              if (index > 0)
                Divider(height: 1, color: scheme.outlineVariant),
              _HistoryRow(
                item: items[index],
                onTap: () => onTap(items[index]),
                onEdit: () => onEdit(items[index]),
                onTrash: () => onTrash(items[index]),
                onSwipeDelete: () => onSwipeDelete(items[index]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.item,
    required this.onTap,
    required this.onEdit,
    required this.onTrash,
    required this.onSwipeDelete,
  });

  final TransactionHistoryItem item;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onTrash;
  final Future<bool> Function() onSwipeDelete;

  @override
  Widget build(BuildContext context) {
    final transaction = item.transaction;
    final income = transaction.type == 'income';
    final semanticColor = income ? AppColors.positive : AppColors.negative;
    final categoryIcon = resolveCategoryIcon(
      item.categoryIconKey ?? item.categoryName,
      income: income,
    );

    return Dismissible(
      key: ValueKey('dismiss-${transaction.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpacing.lg),
        color: Theme.of(context).colorScheme.errorContainer,
        child: Icon(
          Icons.delete_outline_rounded,
          color: Theme.of(context).colorScheme.onErrorContainer,
        ),
      ),
      confirmDismiss: (_) => onSwipeDelete(),
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: semanticColor.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(
                    categoryIcon,
                    size: 18,
                    color: semanticColor,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        transaction.note?.isNotEmpty == true
                            ? transaction.note!
                            : item.categoryName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.sectionTitle.copyWith(
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${item.categoryName} · ${item.accountName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.metadata.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                AmountText(
                  income
                      ? '+${_formatWholeRupees(transaction.amountPaise)}'
                      : '-${_formatWholeRupees(transaction.amountPaise)}',
                  color: semanticColor,
                ),
                PopupMenuButton<String>(
                  tooltip: 'Transaction actions',
                  onSelected: (action) {
                    if (action == 'edit') onEdit();
                    if (action == 'trash') onTrash();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'trash', child: Text('Move to Trash')),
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

class _TopPill extends StatelessWidget {
  const _TopPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primary,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.arrow_upward_rounded, size: 16, color: scheme.onPrimary),
              const SizedBox(width: AppSpacing.xs),
              Text(
                'Top',
                style: AppTypography.fieldValue.copyWith(
                  color: scheme.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
