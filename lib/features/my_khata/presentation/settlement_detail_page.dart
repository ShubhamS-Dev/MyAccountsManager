import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_form_widgets.dart';
import '../../../app/app_theme.dart';
import '../../../app/app_widgets.dart';
import '../../../app/privacy_state.dart';
import '../../../core/formatting/date_timestamp.dart';
import '../../../core/formatting/money_formatter.dart';
import '../data/khata_repository.dart';
import '../khata_providers.dart';
import 'khata_widgets.dart';

/// One saved settlement: what was adjusted, what was paid, and Undo.
class SettlementDetailPage extends ConsumerWidget {
  const SettlementDetailPage({required this.settlementId, super.key});

  final String settlementId;

  Future<void> _undo(
    BuildContext context,
    WidgetRef ref,
    KhataSettlementDetail detail,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final confirmed = await confirmAction(
      context,
      title: 'Undo this settlement?',
      message: detail.entryCount == 1
          ? 'The entry reopens as it was before.'
          : 'All ${detail.entryCount} entries reopen as they were before.',
      confirmLabel: 'Undo settlement',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await ref.read(khataRepositoryProvider).undoSettlement(settlementId);
      router.pop();
    } on StateError catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settlement = ref.watch(khataSettlementProvider(settlementId));
    final title = settlement.valueOrNull == null
        ? 'Settlement'
        : 'Settlement with ${settlement.valueOrNull!.personName}';
    return settlement.when(
      loading: () => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const SkeletonList(rows: 4),
      ),
      error: (error, stack) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ScreenErrorState(
          message: 'Settlement could not be loaded.',
          onRetry: () => ref.invalidate(khataSettlementProvider(settlementId)),
        ),
      ),
      data: (detail) {
        if (detail == null) {
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: const Center(
              child: EmptyState(
                title: 'Settlement not found',
                message: 'It may have been undone.',
                icon: Icons.search_off_rounded,
              ),
            ),
          );
        }
        return _buildDetail(context, ref, title, detail);
      },
    );
  }

  Widget _buildDetail(
    BuildContext context,
    WidgetRef ref,
    String title,
    KhataSettlementDetail detail,
  ) {
    final hidden = ref.watch(amountsHiddenProvider);
    final scheme = Theme.of(context).colorScheme;
    String money(int paise) =>
        hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(paise);
    String count(int n) => n == 1 ? '1 entry' : '$n entries';
    int applied(List<KhataSettlementLine> lines) =>
        lines.fold(0, (sum, line) => sum + line.appliedPaise);
    int adjusted(List<KhataSettlementLine> lines) =>
        lines.fold(0, (sum, line) => sum + line.adjustedPaise);
    final name = detail.personName;
    final youPaid = detail.cashDirection == khataBorrowed;
    final theyPaid = detail.cashDirection == khataLent;
    final caption = [
      DateOnly.format(detail.date),
      if (detail.note?.isNotEmpty == true) detail.note!,
    ].join(' · ').toUpperCase();

    String groupTitle(List<KhataSettlementLine> lines, bool lent) {
      final cashSide = lines.any((line) => line.cashPaise > 0);
      final who = lent ? '$name owed you' : 'You owed $name';
      return cashSide
          ? '$who · ${money(applied(lines))} cleared'
          : '$who · ${money(adjusted(lines))} adjusted';
    }

    // Plain-language summary of the adjustment, from the saved rows.
    String? info;
    if (detail.adjustedPaise > 0) {
      final cashSide = theyPaid ? detail.receivable : detail.payable;
      final otherLent = !theyPaid;
      final owedOther = otherLent
          ? 'The ${money(detail.adjustedPaise)} $name owed you'
          : 'The ${money(detail.adjustedPaise)} you owed $name';
      final against = cashSide.length == 1
          ? '${money(detail.adjustedPaise)} of the '
                '${money(cashSide.single.item.entry.amountPaise)} '
                '${otherLent ? 'you owed' : '$name owed you'} on '
                '“${khataEntryLabel(cashSide.single.item)}”'
          : '${money(detail.adjustedPaise)} of what '
                '${otherLent ? 'you owed' : '$name owed you'}';
      // From the saved rows, so later payments do not change the wording.
      final fullyCleared = cashSide.every((line) => line.clearedEntry);
      final paid = switch (detail.cashDirection) {
        null => '',
        _ =>
          ' ${youPaid ? 'You paid' : '$name paid'} '
              '${fullyCleared ? 'the remaining ' : ''}${money(detail.cashPaise)}.',
      };
      info = '$owedOther was cancelled against $against.$paid';
    }

    final undoCaption = [
      detail.entryCount == 1
          ? 'Undo reopens the entry'
          : 'Undo reopens all ${detail.entryCount} entries',
      if (detail.cashPaise > 0)
        ' and removes the ${money(detail.cashPaise)} payment record',
      if (detail.excessEntry != null) ' and the extra entry',
      '.',
    ].join();

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.lg,
        ),
        children: [
          AppCard(
            key: const ValueKey('settlement-math'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  caption,
                  style: AppTypography.metadata.copyWith(
                    color: scheme.onSurfaceVariant,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (detail.receivable.isNotEmpty) ...[
                  _Row(
                    label:
                        '$name owed you · ${count(detail.receivable.length)}',
                    amount: money(applied(detail.receivable)),
                    color: scheme.positiveText,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                if (detail.payable.isNotEmpty)
                  _Row(
                    label: 'You owed $name · ${count(detail.payable.length)}',
                    amount: money(applied(detail.payable)),
                    color: scheme.negativeText,
                  ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Divider(height: 1),
                ),
                _Row(
                  label: youPaid
                      ? 'Paid to $name'
                      : theyPaid
                      ? 'Received from $name'
                      : 'Nothing to pay',
                  amount: money(detail.cashPaise),
                  color: scheme.onSurface,
                  bold: true,
                ),
              ],
            ),
          ),
          for (final (lines, lent) in [
            (detail.receivable, true),
            (detail.payable, false),
          ])
            if (lines.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              _Caption(groupTitle(lines, lent).toUpperCase()),
              const SizedBox(height: AppSpacing.sm),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (index, line) in lines.indexed) ...[
                      if (index > 0) const Divider(height: 1, indent: 68),
                      _LineTile(line: line, hidden: hidden),
                    ],
                  ],
                ),
              ),
            ],
          if (detail.excessEntry case final extra?) ...[
            const SizedBox(height: AppSpacing.md),
            const _Caption('EXTRA ENTRY'),
            const SizedBox(height: AppSpacing.sm),
            AppCard(
              padding: EdgeInsets.zero,
              child: KhataEntryTile(
                item: extra,
                hidden: hidden,
                onTap: () => context.push('/khata/entries/${extra.entry.id}'),
              ),
            ),
          ],
          if (info != null) ...[
            const SizedBox(height: AppSpacing.md),
            KhataInfoCard(
              key: const ValueKey('settlement-info'),
              color: AppColors.primary,
              textColor: scheme.onPrimaryContainer,
              icon: Icons.info_outline_rounded,
              text: info,
            ),
          ],
        ],
      ),
      bottomNavigationBar: StickyActionBar(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                top: AppSpacing.xs,
                bottom: AppSpacing.xs,
              ),
              child: Text(
                undoCaption,
                textAlign: TextAlign.center,
                semanticsLabel: maskedAmountSemantics(undoCaption),
                style: AppTypography.metadata.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('settlement-undo'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: scheme.negativeText,
                  side: BorderSide(
                    color: scheme.negativeText.withValues(alpha: .4),
                  ),
                ),
                onPressed: () => _undo(context, ref, detail),
                icon: const Icon(Icons.undo_rounded, size: 18),
                label: const Text('Undo settlement'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: AppSpacing.xs),
    child: Text(
      text,
      semanticsLabel: maskedAmountSemantics(text),
      style: AppTypography.metadata.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        letterSpacing: 1,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.amount,
    required this.color,
    this.bold = false,
  });

  final String label;
  final String amount;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: bold
                ? AppTypography.fieldValue.copyWith(fontWeight: FontWeight.w800)
                : AppTypography.supporting,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        AmountText(
          amount,
          color: color,
          style: bold ? AppTypography.sectionTitle : null,
        ),
      ],
    ),
  );
}

/// One entry in a settlement; opens Entry details.
class _LineTile extends StatelessWidget {
  const _LineTile({required this.line, required this.hidden});

  final KhataSettlementLine line;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    String money(int paise) =>
        hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(paise);
    final item = line.item;
    final color = khataDirectionColor(context, item.entry.direction);
    final subtitle = line.cashPaise > 0
        ? [
            if (line.adjustedPaise > 0) '${money(line.adjustedPaise)} adjusted',
            '${money(line.cashPaise)} ${item.isLent ? 'received' : 'paid'}',
          ].join(' + ')
        : '${khataDirectionLabel(item.entry.direction)} · '
              '${DateOnly.format(item.entry.entryDate)}';
    final pill = !item.isSettled
        ? StatusPill(
            label: khataOpenLabel(item, hidden: hidden),
            color: color,
          )
        : line.cashPaise > 0
        ? StatusPill(label: 'Settled', color: scheme.positiveText)
        : StatusPill.adjusted(context);
    return MergeSemantics(
      child: InkWell(
        onTap: () => context.push('/khata/entries/${item.entry.id}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + 4,
          ),
          child: Row(
            children: [
              IconBadge(
                icon: khataDirectionIcon(item.entry.direction),
                color: color,
                size: 40,
                iconSize: 19,
              ),
              const SizedBox(width: AppSpacing.sm + 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      khataEntryLabel(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.fieldValue.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      semanticsLabel: maskedAmountSemantics(subtitle),
                      style: AppTypography.metadata.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  AmountText(money(item.entry.amountPaise), color: color),
                  const SizedBox(height: 3),
                  pill,
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
