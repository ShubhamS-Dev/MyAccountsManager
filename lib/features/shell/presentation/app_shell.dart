import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_theme.dart';
import '../../../app/app_widgets.dart';
import '../../../app/privacy_state.dart';
import '../../../core/formatting/date_timestamp.dart';
import '../../../core/formatting/money_formatter.dart';
import '../../../core/time/today_provider.dart';
import '../../accounts/accounts_providers.dart';
import '../../accounts/presentation/account_balance_label.dart';
import '../../accounts/presentation/accounts_page.dart';
import '../../budgets/budget_providers.dart';
import '../../budgets/presentation/budget_page.dart';
import '../../my_khata/khata_providers.dart';
import '../../my_khata/presentation/my_khata_page.dart';
import '../../notifications/notifications_providers.dart';
import '../../reports/presentation/reports_page.dart';
import '../../reports/reports_view_mode.dart';
import '../../settings/presentation/more_page.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/transactions_providers.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;

  static const _destinations = [
    _ShellDestination(label: 'Home', icon: Icons.home_rounded),
    _ShellDestination(
      label: 'Accounts',
      icon: Icons.account_balance_wallet_rounded,
    ),
    _ShellDestination(label: 'Reports', icon: Icons.insights_rounded),
    _ShellDestination(label: 'MyKhata', icon: Icons.people_alt_rounded),
    _ShellDestination(label: 'More', icon: Icons.grid_view_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    // Back on any other tab returns to Home before leaving the app.
    return PopScope(
      canPop: _selectedIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _selectedIndex = 0);
      },
      child: _buildScaffold(context),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_destinations[_selectedIndex].label),
        actions: [
          if (_selectedIndex == 0)
            IconButton(
              tooltip: 'History',
              onPressed: () => context.push('/history'),
              icon: const Icon(Icons.receipt_long_rounded),
            ),
          const _ActivityBell(),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          _HomeDashboardPage(
            onNavigate: (index) => setState(() => _selectedIndex = index),
          ),
          const AccountsPage(),
          const ReportsPage(),
          const MyKhataPage(),
          const MorePage(),
        ],
      ),
      floatingActionButton: _selectedIndex == 4
          ? null
          : AddTransactionFab(
              // MyKhata entries never touch Accounts, so that tab adds a
              // khata entry instead of a regular transaction.
              onPressed: () => context.push(
                _selectedIndex == 3 ? '/khata/entries/new' : '/transaction/new',
              ),
              tooltip: _selectedIndex == 3
                  ? 'Add khata entry'
                  : 'Add transaction',
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) =>
            setState(() => _selectedIndex = index),
        destinations: _destinations
            .map(
              (destination) => NavigationDestination(
                icon: Icon(destination.icon),
                label: destination.label,
              ),
            )
            .toList(),
      ),
    );
  }
}

class _ShellDestination {
  const _ShellDestination({required this.label, required this.icon});
  final String label;
  final IconData icon;
}

class _HomeDashboardPage extends ConsumerStatefulWidget {
  const _HomeDashboardPage({required this.onNavigate});

  final ValueChanged<int> onNavigate;

  @override
  ConsumerState<_HomeDashboardPage> createState() => _HomeDashboardPageState();
}

class _HomeDashboardPageState extends ConsumerState<_HomeDashboardPage> {
  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final hideAmounts = ref.watch(amountsHiddenProvider);
    final today = ref.watch(todayProvider);
    final latestTransactions = ref.watch(
      transactionHistoryProvider(const TransactionHistoryFilter()),
    );
    final accounts = ref.watch(activeAccountsProvider);
    final totalBalance = ref.watch(totalActiveBalancePaiseProvider);
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        112,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'OVERVIEW',
                    style: AppTypography.metadata.copyWith(
                      color: scheme.primary,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  const Text('Your finances', style: AppTypography.screenTitle),
                  Text(
                    '$_greeting 👋',
                    style: AppTypography.supporting.copyWith(
                      color: scheme.primary,
                    ),
                  ),
                  Text(
                    'A clear view of your money this month.',
                    style: AppTypography.supporting.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: hideAmounts ? 'Show amounts' : 'Hide amounts',
              onPressed: () =>
                  ref.read(amountsHiddenProvider.notifier).set(!hideAmounts),
              icon: Icon(
                hideAmounts
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'TOTAL ACCOUNT BALANCE',
                style: AppTypography.metadata.copyWith(
                  color: scheme.onSurfaceVariant,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              totalBalance.when(
                loading: () => SizedBox(
                  height: AppSpacing.xxl,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ),
                error: (error, stack) => Text(
                  'Balance unavailable',
                  style: AppTypography.transactionAmount.copyWith(
                    color: scheme.error,
                  ),
                ),
                data: (value) => AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(
                    hideAmounts
                        ? hiddenAmountMask
                        : MoneyFormatter.formatPaise(value),
                    semanticsLabel: hideAmounts ? 'amount hidden' : null,
                    key: ValueKey('$hideAmounts-$value'),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.balance.copyWith(
                      color: hideAmounts
                          ? scheme.onSurface
                          : value < 0
                          ? scheme.negativeText
                          : scheme.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Across active Accounts · MyKhata excluded',
                style: AppTypography.supporting.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _MonthExpenseCard(
          hidden: hideAmounts,
          onTap: () {
            ref.read(reportsViewModeProvider.notifier).set('simple');
            ref.read(reportsCurrentMonthRequestProvider.notifier).request();
            widget.onNavigate(2);
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        const _BudgetSummary(),
        const SizedBox(height: AppSpacing.lg),
        const SectionHeader(title: 'Quick actions'),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: _QuickAction(
                icon: Icons.north_east_rounded,
                label: 'Expense',
                color: scheme.negativeText,
                onTap: () => context.push('/transaction/new?type=expense'),
              ),
            ),
            Expanded(
              child: _QuickAction(
                icon: Icons.south_west_rounded,
                label: 'Income',
                color: scheme.positiveText,
                onTap: () => context.push('/transaction/new?type=income'),
              ),
            ),
            Expanded(
              child: _QuickAction(
                icon: Icons.account_balance_wallet_rounded,
                label: 'Accounts',
                color: scheme.primary,
                onTap: () => widget.onNavigate(1),
              ),
            ),
            Expanded(
              child: _QuickAction(
                icon: Icons.people_alt_rounded,
                label: 'MyKhata',
                color: AppColors.violet,
                onTap: () => widget.onNavigate(3),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _KhataSummaryCard(
          hidden: hideAmounts,
          onTap: () => widget.onNavigate(3),
        ),
        const SizedBox(height: AppSpacing.lg),
        SectionHeader(
          title: 'Your Accounts',
          action: 'View all',
          onAction: () => widget.onNavigate(1),
        ),
        const SizedBox(height: AppSpacing.sm),
        accounts.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, stack) => Text(
            'Accounts unavailable.',
            style: AppTypography.supporting.copyWith(color: scheme.error),
          ),
          data: (items) {
            if (items.isEmpty) {
              return EmptyState(
                title: 'Start with an account',
                message:
                    'Add a bank, wallet or cash account to see your money in one place.',
                icon: Icons.account_balance_wallet_outlined,
                actionLabel: 'Add account',
                onAction: () => context.push('/accounts/new'),
              );
            }
            final ordered = [
              ...items.where((a) => a.isPinned),
              ...items.where((a) => !a.isPinned),
            ];
            return SizedBox(
              height: AppSpacing.xxl * 2 + AppSpacing.md,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: ordered.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(width: AppSpacing.sm),
                itemBuilder: (context, index) {
                  final account = ordered[index];
                  final gradient =
                      AppColors.accountGradients[index %
                          AppColors.accountGradients.length];
                  return SizedBox(
                    width: 196,
                    child: MergeSemantics(
                      child: GradientCard(
                        colors: gradient,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.sm,
                        ),
                        radius: AppRadius.card,
                        onTap: () => context.push('/accounts/${account.id}'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.account_balance_wallet_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              account.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.sectionTitle.copyWith(
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            if (hideAmounts)
                              Text(
                                hiddenAmountMask,
                                semanticsLabel: 'amount hidden',
                                style: AppTypography.transactionAmount.copyWith(
                                  color: Colors.white,
                                ),
                              )
                            else
                              DefaultTextStyle(
                                style: AppTypography.transactionAmount.copyWith(
                                  color: Colors.white,
                                ),
                                child: AccountBalanceLabel(
                                  accountId: account.id,
                                  color: Colors.white,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        SectionHeader(
          title: 'Recent transactions',
          action: 'View all',
          onAction: () => context.push('/history'),
        ),
        const SizedBox(height: AppSpacing.sm),
        latestTransactions.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, stack) => Text(
            'Transactions unavailable.',
            style: AppTypography.supporting.copyWith(color: scheme.error),
          ),
          data: (items) {
            if (items.isEmpty) {
              return AppCard(
                child: EmptyState(
                  title: 'Nothing here yet',
                  message: 'Your recent income and expenses will show up here.',
                  icon: Icons.receipt_long_rounded,
                  actionLabel: 'Add transaction',
                  onAction: () => context.push('/transaction/new'),
                ),
              );
            }
            // Scheduled items are summarised separately so Recent shows
            // only money that has already moved.
            final scheduled = items
                .where(
                  (item) =>
                      isScheduledDate(item.transaction.transactionDate, today),
                )
                .toList();
            final recent = items
                .where(
                  (item) =>
                      !isScheduledDate(item.transaction.transactionDate, today),
                )
                .take(6)
                .toList();
            final nextScheduled = scheduled.isEmpty
                ? null
                : scheduled
                      .map((item) => item.transaction.transactionDate)
                      .reduce((a, b) => a < b ? a : b);
            return Column(
              children: [
                if (nextScheduled != null) ...[
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      onTap: () => context.push('/transactions/scheduled'),
                      leading: Icon(
                        Icons.schedule_rounded,
                        color: scheme.secondary,
                      ),
                      title: Text(
                        'Upcoming',
                        style: AppTypography.fieldValue.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        '${scheduled.length} scheduled · next on '
                        '${DateOnly.format(nextScheduled)}',
                        style: AppTypography.supporting.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                if (recent.isNotEmpty)
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < recent.length; i++) ...[
                          _RecentTransaction(
                            item: recent[i],
                            hidden: hideAmounts,
                          ),
                          if (i != recent.length - 1)
                            Divider(height: 1, color: scheme.outlineVariant),
                        ],
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Budget progress, or a prompt to set one.
class _BudgetSummary extends ConsumerWidget {
  const _BudgetSummary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final status = ref.watch(budgetStatusProvider);
    if (!status.hasValue) return const SizedBox.shrink();
    final current = status.requireValue;
    if (current != null) {
      return BudgetProgressCard(
        status: current,
        onTap: () => context.push('/more/budgets'),
      );
    }
    return AppCard(
      key: const ValueKey('home-set-budget'),
      onTap: () => context.push('/more/budgets'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 4,
      ),
      child: Row(
        children: [
          Icon(Icons.savings_outlined, color: scheme.primary),
          const SizedBox(width: AppSpacing.sm + 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Set a monthly budget',
                  style: AppTypography.fieldValue.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Get alerts at 80% and 100%',
                  style: AppTypography.metadata.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

/// Only this month's spending; the breakdown lives in Reports.
class _MonthExpenseCard extends ConsumerWidget {
  const _MonthExpenseCard({required this.hidden, required this.onTap});

  final bool hidden;
  final VoidCallback onTap;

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
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final month = DateOnly.fromUtcEpochMilliseconds(
      ref.watch(todayProvider),
    ).month;
    final spent = ref.watch(monthExpensePaiseProvider);
    return Semantics(
      button: true,
      hint: "Opens this month's report",
      child: AppCard(
        key: const ValueKey('home-month-expense'),
        onTap: onTap,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: scheme.negativeText.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.north_east_rounded,
                color: scheme.negativeText,
                size: 22,
              ),
            ),
            const SizedBox(width: AppSpacing.sm + 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Spent in ${_months[month - 1]}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.supporting.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  spent.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                      child: LinearProgressIndicator(),
                    ),
                    error: (error, stack) => Text(
                      'Unavailable',
                      style: AppTypography.transactionAmount.copyWith(
                        color: scheme.error,
                      ),
                    ),
                    data: (value) => FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        hidden
                            ? hiddenAmountMask
                            : MoneyFormatter.formatPaise(value),
                        semanticsLabel: hidden ? 'amount hidden' : null,
                        maxLines: 1,
                        softWrap: false,
                        style: AppTypography.amountInput.copyWith(
                          color: hidden
                              ? scheme.onSurface
                              : scheme.negativeText,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 21),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              label,
              style: AppTypography.metadata,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Opens the Activity center; the badge counts overdue and due-today
/// MyKhata entries.
class _ActivityBell extends ConsumerWidget {
  const _ActivityBell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(attentionCountProvider);
    return IconButton(
      tooltip: count == 0 ? 'Activity center' : 'Activity center, $count due',
      onPressed: () => context.push('/activity'),
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text(count > 99 ? '99+' : '$count'),
        child: Icon(
          count > 0
              ? Icons.notifications_active_rounded
              : Icons.notifications_none_rounded,
        ),
      ),
    );
  }
}

class _RecentTransaction extends StatelessWidget {
  const _RecentTransaction({required this.item, required this.hidden});
  final TransactionHistoryItem item;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final income = item.transaction.type == 'income';
    final color = income ? scheme.positiveText : scheme.negativeText;
    return ListTile(
      minVerticalPadding: 10,
      onTap: () => context.push('/transaction/${item.transaction.id}'),
      leading: CategoryIconBadge(
        iconKey: item.categoryIconKey,
        categoryName: item.categoryName,
        colorValue: item.categoryColorValue,
        income: income,
      ),
      title: Text(
        item.transaction.note?.isNotEmpty == true
            ? item.transaction.note!
            : item.categoryName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.fieldValue.copyWith(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        '${DateOnly.format(item.transaction.transactionDate)} · ${item.accountName}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.metadata.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: Text(
        hidden
            ? hiddenAmountMask
            : '${income ? '+' : '-'}${MoneyFormatter.formatPaise(item.transaction.amountPaise)}',
        semanticsLabel: hidden ? 'amount hidden' : null,
        style: AppTypography.transactionAmount.copyWith(color: color),
      ),
    );
  }
}

/// Separate MyKhata position. Never included in Account totals above.
class _KhataSummaryCard extends ConsumerWidget {
  const _KhataSummaryCard({required this.hidden, required this.onTap});

  final bool hidden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totals = ref.watch(khataTotalsProvider).valueOrNull;
    final scheme = Theme.of(context).colorScheme;
    String money(int paise) =>
        hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(paise);
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.sm + 4),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.violet.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.people_alt_rounded,
              color: AppColors.violet,
              size: 19,
            ),
          ),
          const SizedBox(width: AppSpacing.sm + 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MyKhata',
                  style: AppTypography.fieldValue.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  totals == null || totals.people == 0
                      ? 'Track money lent and borrowed'
                      : 'Separate ledger · not in Account totals',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.metadata.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (totals != null && totals.people > 0) ...[
            _KhataFigure(
              label: "You'll get",
              value: money(totals.receivablePaise),
              color: scheme.positiveText,
            ),
            const SizedBox(width: AppSpacing.md),
            _KhataFigure(
              label: "You'll give",
              value: money(totals.payablePaise),
              color: scheme.negativeText,
            ),
          ] else
            Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

class _KhataFigure extends StatelessWidget {
  const _KhataFigure({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Text(
        label,
        style: AppTypography.metadata.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      Text(
        value,
        semanticsLabel: maskedAmountSemantics(value),
        style: AppTypography.fieldValue.copyWith(
          color: color,
          fontWeight: FontWeight.w800,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}
