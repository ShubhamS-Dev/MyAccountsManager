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
import '../../transactions/transactions_providers.dart';
import '../domain/report.dart';
import '../domain/simple_report_period.dart';
import '../reports_view_mode.dart';

class SimpleReportsPage extends ConsumerStatefulWidget {
  const SimpleReportsPage({super.key});

  @override
  ConsumerState<SimpleReportsPage> createState() => _SimpleReportsPageState();
}

class _SimpleReportsPageState extends ConsumerState<SimpleReportsPage> {
  SimpleReportPeriod _period = SimpleReportPeriod.month;
  int? _anchor;
  String? _accountId;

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

  @override
  Widget build(BuildContext context) {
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
        final range = switch (_period) {
          SimpleReportPeriod.month => SimpleReportPeriodRange.month(anchor),
          SimpleReportPeriod.year => SimpleReportPeriodRange.year(anchor),
          SimpleReportPeriod.allTime =>
            dates.isEmpty
                ? SimpleReportPeriodRange.month(today)
                : SimpleReportPeriodRange.allTime(dates.first, today),
        };
        final filter = ReportFilter(range: range, accountId: _accountId);
        final data = ReportData.build(items, filter, today);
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

        return ListView(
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
                _anchor = today;
              }),
            ),
            if (_period != SimpleReportPeriod.allTime || dates.isNotEmpty) ...[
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
                        child: Text(
                          _period == SimpleReportPeriod.month
                              ? _monthYear(anchor)
                              : DateOnly.fromUtcEpochMilliseconds(
                                  anchor,
                                ).year.toString(),
                          style: AppTypography.sectionTitle,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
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
                    'Balance = Income − Expenses.'
                    '${_period == SimpleReportPeriod.month ? " Last month's expenses were ${hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(previousMonth.expense)}." : ''}',
                    style: AppTypography.metadata.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 2,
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
