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
import '../data/khata_repository.dart';
import '../khata_providers.dart';
import 'khata_widgets.dart';

class KhataEntryDetailsPage extends ConsumerWidget {
  const KhataEntryDetailsPage({required this.entryId, super.key});

  final String entryId;

  Future<void> _deleteEntry(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final confirmed = await confirmAction(
      context,
      title: 'Delete entry?',
      message: 'This entry will be removed from the ledger.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await ref.read(khataRepositoryProvider).deleteEntry(entryId);
      router.pop();
      messenger.showSnackBar(const SnackBar(content: Text('Entry deleted')));
    } on StateError catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _deleteRepayment(
    BuildContext context,
    WidgetRef ref,
    KhataRepaymentRow repayment, {
    required bool reopens,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await confirmAction(
      context,
      title: reopens ? 'Remove payment and reopen?' : 'Remove payment?',
      message:
          '${ref.read(amountsHiddenProvider) ? 'This payment' : MoneyFormatter.formatPaise(repayment.amountPaise)} will be added back to what is due.'
          '${reopens ? ' The entry will be open again.' : ''}',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await ref.read(khataRepositoryProvider).deleteRepayment(repayment.id);
    } on StateError catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _topUp(
    BuildContext context,
    WidgetRef ref,
    KhataEntryItem item,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final amount = await showDialog<int>(
      context: context,
      builder: (dialogContext) => _TopUpDialog(item: item),
    );
    if (amount == null) return;
    try {
      await ref
          .read(khataRepositoryProvider)
          .topUpEntry(entryId: entryId, amountPaise: amount);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ref.read(amountsHiddenProvider)
                ? 'Amount added'
                : '${MoneyFormatter.formatPaise(amount)} added',
          ),
        ),
      );
    } on StateError catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } on ArgumentError {
      messenger.showSnackBar(
        const SnackBar(content: Text('That amount is too large.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = ref.watch(khataEntryProvider(entryId));
    final item = entry.valueOrNull;
    final open = item != null && !item.isSettled;
    final hasPayments = (item?.repaidPaise ?? 0) > 0;
    // The extra entry of a settlement changes only by undoing it.
    final fromSettlement = item?.entry.settlementId != null;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Entry details'),
        actions: [
          if (open && !fromSettlement)
            IconButton(
              key: const ValueKey('khata-entry-edit'),
              tooltip: 'Edit entry',
              onPressed: () => context.push('/khata/entries/$entryId/edit'),
              icon: const Icon(Icons.edit_outlined),
            ),
          if (open)
            IconButton(
              key: const ValueKey('khata-entry-delete'),
              tooltip: fromSettlement
                  ? 'Undo the settlement first'
                  : hasPayments
                  ? 'Undo or remove its payments first'
                  : 'Delete entry',
              color: scheme.negativeText,
              onPressed: hasPayments || fromSettlement
                  ? null
                  : () => _deleteEntry(context, ref),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: entry.when(
        loading: () => const SkeletonList(rows: 5),
        error: (error, stack) => ScreenErrorState(
          message: 'Entry could not be loaded.',
          onRetry: () => ref.invalidate(khataEntryProvider(entryId)),
        ),
        data: (item) {
          if (item == null) {
            return const Center(
              child: EmptyState(
                title: 'Entry not found',
                message: 'It may have been deleted.',
                icon: Icons.search_off_rounded,
              ),
            );
          }
          return _EntryBody(
            item: item,
            onTopUp: () => _topUp(context, ref, item),
            onRemove: (repayment, reopens) =>
                _deleteRepayment(context, ref, repayment, reopens: reopens),
          );
        },
      ),
    );
  }
}

/// Everything below the app bar for a loaded entry.
class _EntryBody extends ConsumerWidget {
  const _EntryBody({
    required this.item,
    required this.onTopUp,
    required this.onRemove,
  });

  final KhataEntryItem item;
  final VoidCallback onTopUp;
  final void Function(KhataRepaymentRow repayment, bool reopens) onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(amountsHiddenProvider);
    final scheme = Theme.of(context).colorScheme;
    String money(int paise) =>
        hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(paise);
    final row = item.entry;
    final entryId = row.id;
    final name = item.personName;
    final lent = item.isLent;
    final color = khataDirectionColor(context, row.direction);
    final overdue = isOverdue(item);
    final repayments = ref.watch(khataRepaymentsProvider(entryId));
    final rows = repayments.valueOrNull ?? const <KhataRepaymentRow>[];

    // Settlements this entry is part of, to name the other side's entries.
    final settlementIds = {
      for (final repayment in rows)
        if (repayment.settlementId != null) repayment.settlementId!,
    };
    final settlements = {
      for (final id in settlementIds)
        if (ref.watch(khataSettlementProvider(id)).valueOrNull
            case final detail?)
          id: detail,
    };

    // Net hint: open entries with this person in the other direction.
    final personItems =
        ref.watch(khataEntriesProvider(row.personId)).valueOrNull ??
        const <KhataEntryItem>[];
    var receivable = 0;
    var payable = 0;
    for (final other in personItems) {
      if (other.isSettled) continue;
      if (other.isLent) {
        receivable += other.outstandingPaise;
      } else {
        payable += other.outstandingPaise;
      }
    }
    final net = receivable - payable;
    final opposite = lent ? payable : receivable;
    final String? hintTitle;
    final String? hintText;
    if (item.isSettled || opposite <= 0) {
      hintTitle = null;
      hintText = null;
    } else if (lent) {
      hintTitle = 'You also owe $name ${money(opposite)}';
      hintText = net < 0
          ? 'Settle up to adjust it. You pay ${money(-net)}.'
          : net > 0
          ? 'Settle up to adjust it. $name pays you ${money(net)}.'
          : 'Settle up to adjust it. Nothing is left to pay.';
    } else {
      hintTitle = '$name also owes you ${money(opposite)}';
      hintText = net < 0
          ? 'Settle up to adjust it and pay only ${money(-net)}.'
          : net > 0
          ? 'Settle up to adjust it. $name pays you ${money(net)}.'
          : 'Settle up to adjust it. Nothing is left to pay.';
    }

    final latest = rows.isEmpty
        ? null
        : rows.reduce((a, b) => b.createdAt > a.createdAt ? b : a);
    final latestSettlement = rows
        .where((r) => r.settlementId != null)
        .fold<KhataRepaymentRow?>(
          null,
          (best, r) => best == null || r.createdAt > best.createdAt ? r : best,
        );
    final infoDetail = latestSettlement == null
        ? null
        : settlements[latestSettlement.settlementId];
    final infoDate = latestSettlement == null
        ? ''
        : DateOnly.format(latestSettlement.repaymentDate);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      children: [
        AppCard(
          key: const ValueKey('khata-entry-header'),
          padding: const EdgeInsets.all(AppSpacing.md + 4),
          child: Column(
            children: [
              IconBadge(
                icon: item.isSettled
                    ? Icons.verified_rounded
                    : khataDirectionIcon(row.direction),
                color: item.isSettled ? scheme.positiveText : color,
                size: 52,
                iconSize: 26,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                item.isSettled
                    ? (lent ? 'Received in full' : 'Paid in full')
                    : lent
                    ? '$name owes you'
                    : 'You owe $name',
                style: AppTypography.supporting.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              AmountText(
                money(item.isSettled ? row.amountPaise : item.outstandingPaise),
                color: item.isSettled ? scheme.onSurface : color,
                style: AppTypography.balance.copyWith(fontSize: 28),
              ),
              if (!item.isSettled || overdue) ...[
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  alignment: WrapAlignment.center,
                  children: [
                    if (!item.isSettled)
                      StatusPill(
                        label: lent ? 'To get' : 'To give',
                        color: color,
                      ),
                    if (overdue)
                      StatusPill(
                        label: 'Overdue',
                        color: scheme.negativeText,
                        icon: Icons.schedule_rounded,
                      ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              RepaymentProgressBar(
                repaid: item.repaidPaise,
                total: row.amountPaise,
                color: item.isSettled ? scheme.positiveText : color,
                height: 7,
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      '${lent ? 'Received' : 'Paid'} ${money(item.repaidPaise)}',
                      semanticsLabel: maskedAmountSemantics(
                        '${lent ? 'Received' : 'Paid'} ${money(item.repaidPaise)}',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.metadata.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      'of ${money(row.amountPaise)}',
                      semanticsLabel: hidden ? 'of amount hidden' : null,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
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
        const SizedBox(height: AppSpacing.md),
        if (hintTitle != null) ...[
          KhataInfoCard(
            key: const ValueKey('khata-entry-settle-hint'),
            color: AppColors.primary,
            textColor: scheme.onPrimaryContainer,
            icon: Icons.swap_horiz_rounded,
            title: hintTitle,
            text: hintText,
            actionLabel: 'Settle up',
            onTap: () => context.push('/khata/people/${row.personId}/settle'),
          ),
          const SizedBox(height: AppSpacing.sm + 4),
        ],
        if (!item.isSettled) ...[
          PrimaryButton(
            key: const ValueKey('khata-entry-pay'),
            label: lent ? 'Received from $name' : 'Paid to $name',
            icon: Icons.payments_outlined,
            gradient: AppColors.heroGradient,
            onPressed: () => context.push('/khata/entries/$entryId/repay'),
          ),
          // A settlement's math is fixed against this amount.
          if (row.settlementId == null && latestSettlement == null)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('khata-entry-add-more'),
                onPressed: onTopUp,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text(
                  'Add more to this entry',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.md),
        ],
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _DetailRow(label: 'Person', value: name),
              const Divider(height: 1),
              _DetailRow(
                label: 'Type',
                value: lent ? 'You gave (lent)' : 'You got (borrowed)',
                valueColor: color,
              ),
              const Divider(height: 1),
              _DetailRow(label: 'Date', value: DateOnly.format(row.entryDate)),
              if (row.dueDate != null) ...[
                const Divider(height: 1),
                _DetailRow(
                  label: 'Due date',
                  value: DateOnly.format(row.dueDate!),
                  valueColor: overdue ? scheme.negativeText : null,
                ),
              ],
              if (row.note != null) ...[
                const Divider(height: 1),
                _DetailRow(label: 'Note', value: row.note!),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        const SectionHeader(title: 'Payments'),
        const SizedBox(height: AppSpacing.sm),
        repayments.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, stack) => ScreenErrorState(
            message: 'Payments could not be loaded.',
            onRetry: () => ref.invalidate(khataRepaymentsProvider(entryId)),
          ),
          data: (rows) {
            if (rows.isEmpty) {
              return AppCard(
                child: EmptyState(
                  title: lent
                      ? 'No payments received yet'
                      : 'No payments made yet',
                  message: lent
                      ? 'Money $name pays you will appear here.'
                      : 'Money you pay $name will appear here.',
                  icon: Icons.history_rounded,
                ),
              );
            }
            return AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (index, repayment) in rows.indexed) ...[
                    if (index > 0) const Divider(height: 1, indent: 64),
                    _PaymentTile(
                      item: item,
                      repayment: repayment,
                      settlement: settlements[repayment.settlementId],
                      hidden: hidden,
                      // On a settled entry only the latest payment is
                      // removable; settlement rows are undone together.
                      onRemove:
                          repayment.settlementId != null ||
                              (item.isSettled && repayment != latest)
                          ? null
                          : () => onRemove(repayment, item.isSettled),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
        if (latestSettlement != null) ...[
          const SizedBox(height: AppSpacing.md),
          KhataInfoCard(
            key: const ValueKey('khata-entry-settlement-info'),
            color: AppColors.primary,
            textColor: scheme.onPrimaryContainer,
            icon: Icons.swap_horiz_rounded,
            title:
                'Part of a settlement on '
                '${infoDate.substring(0, infoDate.length - 5)}',
            text: infoDetail == null || infoDetail.entryCount <= 1
                ? null
                : 'It also settled ${infoDetail.entryCount - 1} other '
                      '${infoDetail.entryCount == 2 ? 'entry' : 'entries'} with $name.',
            actionLabel: 'View',
            onTap: () => context.push(
              '/khata/settlements/${latestSettlement.settlementId}',
            ),
          ),
        ],
        if (item.isSettled) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            latest?.settlementId != null
                ? 'Settled entries are locked. Open the settlement to undo it.'
                : 'Settled entries are locked. Remove the latest payment to reopen.',
            textAlign: TextAlign.center,
            style: AppTypography.metadata.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// One payment on the entry: cash (signed, Received / Paid) or an amount
/// adjusted by a settlement.
class _PaymentTile extends StatelessWidget {
  const _PaymentTile({
    required this.item,
    required this.repayment,
    required this.settlement,
    required this.hidden,
    required this.onRemove,
  });

  final KhataEntryItem item;
  final KhataRepaymentRow repayment;
  final KhataSettlementDetail? settlement;
  final bool hidden;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    String money(int paise) =>
        hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(paise);
    final adjusted = repayment.kind == khataAdjustmentKind;
    final lent = item.isLent;
    final name = item.personName;
    final date = DateOnly.format(repayment.repaymentDate);
    final String amount;
    final Color amountColor;
    final Widget pill;
    final String detail;
    if (adjusted) {
      amount = money(repayment.amountPaise);
      amountColor = scheme.onSurface;
      pill = StatusPill.adjusted(context);
      // The entries on the other side of the same settlement.
      final others = [
        for (final line in settlement?.lines ?? const <KhataSettlementLine>[])
          if (line.item.isLent != lent && line.adjustedPaise > 0) line,
      ]..sort((a, b) => b.adjustedPaise.compareTo(a.adjustedPaise));
      String named(KhataSettlementLine line) {
        final label = line.item.entry.note?.isNotEmpty == true
            ? '“${line.item.entry.note}”'
            : khataDirectionLabel(line.item.entry.direction);
        return '$label ${money(line.adjustedPaise)}';
      }

      final shown = others.take(2).map(named).toList();
      detail = switch (others.length) {
        0 => 'Adjusted in a settlement',
        1 => 'Against ${shown[0]}',
        2 => 'Against ${shown[0]} and ${shown[1]}',
        _ => 'Against ${shown[0]}, ${shown[1]} and ${others.length - 2} more',
      };
    } else {
      final sign = lent ? '+' : '−';
      amount = hidden
          ? hiddenAmountMask
          : '$sign${money(repayment.amountPaise)}';
      amountColor = lent ? scheme.positiveText : scheme.negativeText;
      pill = StatusPill(label: lent ? 'Received' : 'Paid', color: amountColor);
      detail = repayment.note?.isNotEmpty == true
          ? repayment.note!
          : lent
          ? 'Received from $name'
          : 'Paid to $name';
    }
    final subtitle = '$date · $detail';
    final settlementId = repayment.settlementId;
    return ListTile(
      minTileHeight: 56,
      onTap: settlementId == null
          ? null
          : () => context.push('/khata/settlements/$settlementId'),
      leading: IconBadge(
        icon: adjusted ? Icons.swap_horiz_rounded : Icons.payments_outlined,
        color: adjusted ? AppColors.primary : amountColor,
        size: 36,
        iconSize: 17,
      ),
      title: Row(
        children: [
          AmountText(amount, color: amountColor),
          const SizedBox(width: AppSpacing.sm),
          Flexible(child: pill),
        ],
      ),
      subtitle: Text(
        subtitle,
        semanticsLabel: maskedAmountSemantics(subtitle),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.metadata.copyWith(color: scheme.onSurfaceVariant),
      ),
      trailing: onRemove == null
          ? null
          : IconButton(
              tooltip: 'Remove payment',
              onPressed: onRemove,
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 4,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: AppTypography.supporting.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AppTypography.fieldValue.copyWith(
                color: valueColor ?? scheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks how much to add to an open entry; pops the amount in paise.
class _TopUpDialog extends StatefulWidget {
  const _TopUpDialog({required this.item});

  final KhataEntryItem item;

  @override
  State<_TopUpDialog> createState() => _TopUpDialogState();
}

class _TopUpDialogState extends State<_TopUpDialog> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, parseAmountPaise(_controller.text));
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return AlertDialog(
      title: Text(
        item.isLent
            ? 'Add more lent to ${item.personName}'
            : 'Add more borrowed from ${item.personName}',
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Increases this entry and what is still due on it.',
              style: AppTypography.supporting.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            AmountFormField(
              key: const ValueKey('khata-top-up-amount'),
              controller: _controller,
              autofocus: true,
              accent: khataDirectionColor(context, item.entry.direction),
              validator: (value) {
                final amount = parseAmountPaise(value ?? '');
                if (amount == null || amount <= 0) {
                  return 'Enter an amount greater than zero.';
                }
                if (amount + item.entry.amountPaise > khataMaxAmountPaise) {
                  return 'Amount is too large.';
                }
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }
}
