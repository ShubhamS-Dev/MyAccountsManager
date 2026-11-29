import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_theme.dart';
import '../../../app/app_widgets.dart';
import '../../../core/formatting/date_timestamp.dart';
import '../../../core/formatting/money_formatter.dart';
import '../../transactions/data/transactions_repository.dart';

class SimpleReportTransactionsSheet extends StatelessWidget {
  const SimpleReportTransactionsSheet({
    required this.title,
    required this.subtitle,
    required this.transactions,
    required this.hidden,
    super.key,
  });

  final String title;
  final String subtitle;
  final List<TransactionHistoryItem> transactions;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pageContext = context;
    var expense = 0;
    var income = 0;
    for (final item in transactions) {
      if (item.transaction.type == 'income') {
        income += item.transaction.amountPaise;
      } else {
        expense += item.transaction.amountPaise;
      }
    }

    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .78,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: AppTypography.screenTitle),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          subtitle,
                          style: AppTypography.metadata.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close transactions',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                    constraints: const BoxConstraints.tightFor(
                      width: AppSpacing.touchTarget,
                      height: AppSpacing.touchTarget,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: _TotalAmount(
                      label: 'Expenses',
                      value: expense,
                      color: scheme.negativeText,
                      hidden: hidden,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: _TotalAmount(
                      label: 'Income',
                      value: income,
                      color: scheme.positiveText,
                      hidden: hidden,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Divider(height: 1, color: scheme.outlineVariant),
              if (transactions.isEmpty)
                Expanded(
                  child: Center(
                    child: Text(
                      'No transactions in this selection.',
                      style: AppTypography.supporting.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView.separated(
                    key: const ValueKey('simple-report-transactions-list'),
                    itemCount: transactions.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: scheme.outlineVariant),
                    itemBuilder: (context, index) {
                      final item = transactions[index];
                      return _SimpleReportTransactionRow(
                        item: item,
                        hidden: hidden,
                        onTap: () {
                          Navigator.pop(context);
                          pageContext.push(
                            '/transaction/${item.transaction.id}',
                          );
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TotalAmount extends StatelessWidget {
  const _TotalAmount({
    required this.label,
    required this.value,
    required this.color,
    required this.hidden,
  });

  final String label;
  final int value;
  final Color color;
  final bool hidden;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: AppTypography.metadata.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      AmountText(
        hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(value),
        color: color,
        softWrap: false,
      ),
    ],
  );
}

class _SimpleReportTransactionRow extends StatelessWidget {
  const _SimpleReportTransactionRow({
    required this.item,
    required this.hidden,
    required this.onTap,
  });

  final TransactionHistoryItem item;
  final bool hidden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final transaction = item.transaction;
    final income = transaction.type == 'income';
    final scheme = Theme.of(context).colorScheme;

    return InkWell(
      key: ValueKey('report-transaction-${transaction.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            CategoryIconBadge(
              iconKey: item.categoryIconKey,
              categoryName: item.categoryName,
              colorValue: item.categoryColorValue,
              income: income,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    transaction.note?.isNotEmpty == true
                        ? transaction.note!
                        : item.categoryName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.fieldValue,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${item.categoryName} · ${item.accountName} · ${_shortDate(transaction.transactionDate)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.metadata.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            AmountText(
              hidden
                  ? hiddenAmountMask
                  : '${income ? '+' : '−'}${MoneyFormatter.formatPaise(transaction.amountPaise)}',
              color: income ? scheme.positiveText : scheme.negativeText,
              softWrap: false,
            ),
          ],
        ),
      ),
    );
  }
}

String _shortDate(int timestamp) {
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
