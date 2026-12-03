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

/// Settles everything open with one person in one step: the amount both
/// sides cancel is adjusted, and the difference is paid in cash.
class SettleUpPage extends ConsumerStatefulWidget {
  const SettleUpPage({required this.personId, super.key});

  final String personId;

  @override
  ConsumerState<SettleUpPage> createState() => _SettleUpPageState();
}

class _SettleUpPageState extends ConsumerState<SettleUpPage> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  DateTime _date = _today();
  bool _adjust = true;
  bool _saving = false;
  String? _error;

  /// The amount last filled in for the user; while the field still shows it,
  /// it follows the net as the switch or date changes.
  String? _autoAmount;

  bool get _dirty =>
      !_saving &&
      (_noteController.text.trim().isNotEmpty ||
          !_adjust ||
          _date != _today() ||
          !_amountUntouched);

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  int get _paymentDate => DateOnly.toUtcEpochMilliseconds(_date);

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  /// True until the user types their own amount.
  bool get _amountUntouched => _amountController.text == (_autoAmount ?? '');

  /// Keeps an untouched amount field equal to the current net. Runs after
  /// the frame, because changing the controller rebuilds the field. With
  /// amounts hidden the field stays empty, so the net is never shown; an
  /// empty untouched field still pays the full amount.
  void _syncAmount(int netPaise, {required bool hidden}) {
    final text = hidden
        ? ''
        : MoneyFormatter.formatPaise(netPaise, includeSymbol: false);
    if (!_amountUntouched || _amountController.text == text) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_amountUntouched) return;
      setState(() {
        _amountController.text = text;
        _autoAmount = text;
      });
    });
  }

  /// Equal sides can only be cleared by adjusting, so the switch is hidden
  /// and adjusting always applies.
  bool _adjustFor(List<KhataEntryItem> entries) {
    if (_adjust) return true;
    final plan = planKhataSettlement(
      entries: entries,
      paymentDate: _paymentDate,
      adjust: false,
    );
    return plan.receivablePaise == plan.payablePaise;
  }

  KhataSettlementPlan _plan(List<KhataEntryItem> entries, {int? cashPaise}) =>
      planKhataSettlement(
        entries: entries,
        paymentDate: _paymentDate,
        cashPaise: cashPaise,
        adjust: _adjustFor(entries),
      );

  /// Cash typed by the user (the plan's default until they change it: the
  /// net, or the larger side's total when not adjusting); zero when there is
  /// nothing to pay.
  int _cash(KhataSettlementPlan base) => base.direction == null
      ? 0
      : _amountUntouched
      ? base.cashPaise
      : parseAmountPaise(_amountController.text) ?? 0;

  Future<void> _save(List<KhataEntryItem> entries, String name) async {
    if (!_formKey.currentState!.validate()) return;
    final hidden = ref.read(amountsHiddenProvider);
    String money(int paise) => MoneyFormatter.formatPaise(paise);
    final base = _plan(entries);
    final cash = _cash(base);
    final plan = _plan(entries, cashPaise: cash);
    final youPay = plan.direction == khataBorrowed;
    if (plan.excessPaise > 0) {
      final owe = youPay
          ? 'you owe $name ${money(plan.ceilingPaise)}'
          : '$name owes you ${money(plan.ceilingPaise)}';
      final newEntry = youPay
          ? '$name owes you ${money(plan.excessPaise)}'
          : 'you owe $name ${money(plan.excessPaise)}';
      final before = plan.adjustPaise > 0
          ? 'After adjusting ${money(plan.adjustPaise)}, $owe.'
          : '${owe[0].toUpperCase()}${owe.substring(1)}.';
      final confirmed = await confirmAction(
        context,
        title: youPay ? 'More than you owe' : 'More than $name owes you',
        message: hidden
            ? 'This is more than ${youPay ? 'you owe $name' : '$name owes you'}. '
                  'The extra amount will be saved as a new entry: '
                  '${youPay ? '$name owes you' : 'you owe $name'} the extra amount.'
            : '$before The extra ${money(plan.excessPaise)} will be saved as '
                  'a new entry: $newEntry.',
        confirmLabel: hidden
            ? 'Settle with new entry'
            : 'Settle with new entry of ${money(plan.excessPaise)}',
        cancelLabel: 'Back to edit',
      );
      if (!confirmed || !mounted) return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final repository = ref.read(khataRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await repository.recordSettlement(
        personId: widget.personId,
        paymentDate: _paymentDate,
        cashPaise: cash,
        adjust: _adjustFor(entries),
        note: _noteController.text,
        allowExcess: plan.excessPaise > 0,
      );
      if (!mounted) return;
      final message = result.excessEntryId != null
          ? 'Settled, extra saved as a new entry'
          : result.cashPaise == 0 || hidden
          ? 'Settled with $name'
          : 'Settled with $name · ${money(result.cashPaise)} '
                '${result.direction == khataBorrowed ? 'paid' : 'received'}';
      messenger.showSnackBar(
        SnackBar(
          content: Text(message),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              try {
                await repository.undoSettlement(result.settlementId);
              } on StateError catch (error) {
                messenger.showSnackBar(SnackBar(content: Text(error.message)));
              }
            },
          ),
        ),
      );
      context.pop();
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Settlement could not be saved.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(khataEntriesProvider(widget.personId));
    final name =
        ref.watch(khataPersonProvider(widget.personId)).valueOrNull?.name ??
        entries.valueOrNull?.firstOrNull?.personName ??
        '';
    final title = name.isEmpty ? 'Settle up' : 'Settle up with $name';
    return UnsavedChangesGuard(
      dirty: _dirty,
      child: entries.when(
        loading: () => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: const SkeletonList(rows: 4),
        ),
        error: (error, stack) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: ScreenErrorState(
            message: 'Entries could not be loaded.',
            onRetry: () =>
                ref.invalidate(khataEntriesProvider(widget.personId)),
          ),
        ),
        data: (items) {
          final open = items.where((item) => !item.isSettled).toList();
          if (open.isEmpty) {
            return Scaffold(
              appBar: AppBar(title: Text(title)),
              body: const Center(
                child: EmptyState(
                  title: 'Nothing to settle',
                  message: 'Everything with this person is settled.',
                  icon: Icons.verified_outlined,
                ),
              ),
            );
          }
          return _buildForm(context, title, name, items, open);
        },
      ),
    );
  }

  Widget _buildForm(
    BuildContext context,
    String title,
    String name,
    List<KhataEntryItem> items,
    List<KhataEntryItem> open,
  ) {
    final hidden = ref.watch(amountsHiddenProvider);
    final scheme = Theme.of(context).colorScheme;
    String money(int paise) =>
        hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(paise);
    final base = _plan(items);
    if (base.direction != null) _syncAmount(base.cashPaise, hidden: hidden);
    final cash = _cash(base);
    final plan = _plan(items, cashPaise: cash);
    final youPay = base.direction == khataBorrowed;
    final theyPay = base.direction == khataLent;
    final cashColor = youPay ? scheme.negativeText : scheme.positiveText;
    // The switch matters only when the sides differ: equal sides always
    // adjust.
    final bothSides =
        base.receivablePaise > 0 &&
        base.payablePaise > 0 &&
        base.receivablePaise != base.payablePaise;
    final oldest = open
        .map((item) => item.entry.entryDate)
        .reduce((a, b) => a < b ? a : b);

    // Balance after saving, including entries dated after the payment and
    // any extra entry. Positive: they owe you.
    var after = plan.remainingNetPaise;
    for (final item in open) {
      if (item.entry.entryDate > _paymentDate) {
        after += item.isLent ? item.outstandingPaise : -item.outstandingPaise;
      }
    }
    after += youPay ? plan.excessPaise : -plan.excessPaise;
    final settled = plan.settledCount;
    final settledText = switch (settled) {
      0 => 'no entries are marked Settled',
      1 => '1 entry is marked Settled',
      _ => '$settled entries are marked Settled',
    };
    final caption = after == 0
        ? "After saving, $name's balance is ${money(0)} and $settledText. "
              'You can undo it.'
        : 'After saving, ${after > 0 ? "you'll get ${money(after)} from $name" : "you'll give $name ${money(-after)}"} '
              'and $settledText. You can undo it.';

    final typed = cash;
    final buttonLabel = base.direction == null
        ? 'Settle up · nothing to pay'
        : 'Settle${hidden ? (_amountUntouched ? ' full amount' : '') : ' ${MoneyFormatter.formatPaise(typed)}'} · '
              '${youPay ? 'Paid to' : 'Received from'} $name';
    final smallerIsMine = base.receivablePaise <= base.payablePaise;

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Form(
        key: _formKey,
        onChanged: () => setState(() {}),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.lg,
          ),
          children: [
            AppCard(
              key: const ValueKey('settle-up-math'),
              child: Column(
                children: [
                  _MathRow(
                    label: '$name owes you · to get',
                    amount: money(base.receivablePaise),
                    color: scheme.positiveText,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _MathRow(
                    label: 'You owe $name · to give',
                    amount: money(base.payablePaise),
                    color: scheme.negativeText,
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    child: Divider(height: 1),
                  ),
                  _MathRow(
                    label: youPay
                        ? 'You pay $name'
                        : theyPay
                        ? '$name pays you'
                        : 'Nothing to pay',
                    amount: money(base.ceilingPaise),
                    color: scheme.onSurface,
                    bold: true,
                  ),
                ],
              ),
            ),
            if (bothSides) ...[
              const SizedBox(height: AppSpacing.sm + 4),
              AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                child: Builder(
                  builder: (context) {
                    final switchTitle = smallerIsMine
                        ? 'Adjust the ${money(base.receivablePaise)} $name owes you'
                        : 'Adjust the ${money(base.payablePaise)} you owe $name';
                    return SwitchListTile(
                      key: const ValueKey('settle-up-adjust'),
                      contentPadding: EdgeInsets.zero,
                      value: _adjust,
                      onChanged: (value) => setState(() => _adjust = value),
                      title: Text(
                        switchTitle,
                        semanticsLabel: maskedAmountSemantics(switchTitle),
                        style: AppTypography.fieldValue.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        smallerIsMine
                            ? 'It is counted against what you owe, so you pay less.'
                            : 'It is counted against what $name owes you, so they pay less.',
                        style: AppTypography.metadata.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            if (plan.affected.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              const _Caption('WHAT HAPPENS TO EACH ENTRY'),
              const SizedBox(height: AppSpacing.sm),
              AppCard(
                key: const ValueKey('settle-up-preview'),
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (index, allocation)
                        in plan.affected.indexed) ...[
                      if (index > 0) const Divider(height: 1, indent: 68),
                      _PreviewEntryRow(allocation: allocation, hidden: hidden),
                    ],
                  ],
                ),
              ),
            ],
            if (base.direction != null) ...[
              const SizedBox(height: AppSpacing.lg),
              FieldHeading(
                title: youPay ? 'You pay now' : '$name pays you now',
              ),
              AmountFormField(
                key: const ValueKey('settle-up-amount'),
                controller: _amountController,
                accent: cashColor,
                hint: hidden && _amountUntouched
                    ? 'Leave empty to settle full amount'
                    : '0',
                validator: (value) {
                  if (_amountUntouched) return null;
                  final amount = parseAmountPaise(value ?? '');
                  if (amount == null || amount <= 0) {
                    return 'Enter an amount greater than zero.';
                  }
                  if (amount > khataMaxAmountPaise) {
                    return 'Amount is too large.';
                  }
                  return null;
                },
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            DateShortcutField(
              title: theyPay ? 'Received on' : 'Paid on',
              date: _date,
              firstDate: localDateFromStored(oldest),
              lastDate: _today(),
              onChanged: (date) => setState(() => _date = date),
            ),
            if (_date != _today()) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'As of ${DateOnly.format(_paymentDate)}',
                style: AppTypography.metadata.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            const FieldHeading(title: 'Note', hint: 'Optional'),
            TextFormField(
              controller: _noteController,
              maxLength: 500,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'e.g. Paid via UPI',
                counterText: '',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              FormErrorBanner(_error!),
            ],
          ],
        ),
      ),
      bottomNavigationBar: StickyActionBar(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                caption,
                key: const ValueKey('settle-up-caption'),
                textAlign: TextAlign.center,
                semanticsLabel: maskedAmountSemantics(caption),
                style: AppTypography.metadata.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            PrimaryButton(
              key: const ValueKey('settle-up-save'),
              label: buttonLabel,
              icon: Icons.check_rounded,
              gradient: AppColors.heroGradient,
              loading: _saving,
              // Nothing would change (for example a zero amount): no save.
              onPressed: plan.affected.isEmpty
                  ? null
                  : () => _save(items, name),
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
      style: AppTypography.metadata.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        letterSpacing: 1,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _MathRow extends StatelessWidget {
  const _MathRow({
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
  Widget build(BuildContext context) {
    final style = bold
        ? AppTypography.fieldValue.copyWith(fontWeight: FontWeight.w800)
        : AppTypography.supporting;
    return MergeSemantics(
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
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
}

/// One row of the "What happens to each entry" preview.
class _PreviewEntryRow extends StatelessWidget {
  const _PreviewEntryRow({required this.allocation, required this.hidden});

  final KhataSettlementAllocation allocation;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    String money(int paise) =>
        hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(paise);
    final item = allocation.item;
    final color = khataDirectionColor(context, item.entry.direction);
    final parts = [
      if (allocation.adjustedPaise > 0)
        '${money(allocation.adjustedPaise)} adjusted',
      if (allocation.cashPaise > 0)
        '${money(allocation.cashPaise)} ${item.isLent ? 'received' : 'paid'}',
    ];
    final title = '${khataEntryLabel(item)} · ${money(item.entry.amountPaise)}';
    final subtitle =
        '${khataDirectionLabel(item.entry.direction)} · ${parts.join(' + ')}';
    final pill = allocation.settles
        ? 'Settled'
        : '${money(allocation.remainingPaise)} ${item.isLent ? 'to get' : 'to give'}';
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + 4,
        ),
        child: Row(
          children: [
            IconBadge(
              icon: allocation.settles
                  ? Icons.check_rounded
                  : khataDirectionIcon(item.entry.direction),
              color: allocation.settles ? scheme.positiveText : color,
              size: 36,
              iconSize: 18,
            ),
            const SizedBox(width: AppSpacing.sm + 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    semanticsLabel: maskedAmountSemantics(title),
                    style: AppTypography.fieldValue.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 2,
                    semanticsLabel: maskedAmountSemantics(subtitle),
                    style: AppTypography.metadata.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            StatusPill(
              label: pill,
              color: allocation.settles ? scheme.positiveText : color,
            ),
          ],
        ),
      ),
    );
  }
}
