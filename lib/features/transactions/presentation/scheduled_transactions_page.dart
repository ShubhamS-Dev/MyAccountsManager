import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_theme.dart';
import '../../../app/app_widgets.dart';
import '../../../app/privacy_state.dart';
import '../../../core/formatting/date_timestamp.dart';
import '../../../core/time/today_provider.dart';
import '../data/transactions_repository.dart';
import '../transactions_providers.dart';
import 'transaction_list_tile.dart';

class ScheduledTransactionsPage extends ConsumerWidget {
  const ScheduledTransactionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(
      transactionHistoryProvider(const TransactionHistoryFilter()),
    );
    final today = ref.watch(todayProvider);
    final hidden = ref.watch(amountsHiddenProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Scheduled transactions')),
      body: history.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(
              transactionHistoryProvider(const TransactionHistoryFilter()),
            ),
            child: const Text('Could not load scheduled transactions. Retry'),
          ),
        ),
        data: (items) {
          final scheduled = items
              .where(
                (item) =>
                    isScheduledDate(item.transaction.transactionDate, today),
              )
              .toList();
          scheduled.sort(
            (a, b) => a.transaction.transactionDate.compareTo(
              b.transaction.transactionDate,
            ),
          );
          if (scheduled.isEmpty) {
            return const EmptyState(
              title: 'No scheduled transactions',
              message: 'Future-dated transactions will appear here.',
              icon: Icons.schedule_rounded,
            );
          }

          final groups = <int, List<TransactionHistoryItem>>{};
          for (final item in scheduled) {
            groups
                .putIfAbsent(item.transaction.transactionDate, () => [])
                .add(item);
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.xxl,
            ),
            children: [
              SectionHeader(title: 'Upcoming (${scheduled.length})'),
              const SizedBox(height: AppSpacing.sm),
              for (final group in groups.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(
                    top: AppSpacing.sm,
                    bottom: AppSpacing.xs,
                  ),
                  child: Text(
                    DateOnly.format(group.key),
                    style: AppTypography.sectionTitle,
                  ),
                ),
                for (final item in group.value)
                  TransactionListTile(
                    key: ValueKey(item.transaction.id),
                    item: item,
                    scheduled: true,
                    hidden: hidden,
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}
