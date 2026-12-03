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
import '../../../core/platform/external_apps.dart';
import '../../../core/time/today_provider.dart';
import '../data/khata_messages.dart';
import '../data/khata_repository.dart';
import '../khata_providers.dart';
import 'khata_widgets.dart';

class PersonDetailsPage extends ConsumerWidget {
  const PersonDetailsPage({required this.personId, super.key});

  final String personId;

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    KhataPersonRow person,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final confirmed = await confirmAction(
      context,
      title: 'Remove ${person.name}?',
      message:
          'This person has no open or settled entries. They will be removed '
          'along with any entries you deleted earlier.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await ref.read(khataRepositoryProvider).deletePerson(person.id);
      router.pop();
    } on StateError catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  void _showMenu(
    BuildContext context,
    WidgetRef ref,
    KhataPersonRow person,
    bool hasEntries,
  ) {
    showActionSheet(
      context,
      title: person.name,
      actions: (sheetContext) => [
        ActionSheetTile(
          icon: Icons.edit_outlined,
          label: 'Edit person',
          onTap: () {
            Navigator.pop(sheetContext);
            context.push('/khata/people/${person.id}/edit');
          },
        ),
        ActionSheetTile(
          icon: Icons.person_remove_outlined,
          label: 'Remove person',
          subtitle: hasEntries
              ? 'Only people without entries can be removed'
              : null,
          destructive: true,
          enabled: !hasEntries,
          onTap: () {
            Navigator.pop(sheetContext);
            _delete(context, ref, person);
          },
        ),
      ],
    );
  }

  Future<void> _launch(
    BuildContext context,
    WidgetRef ref,
    Uri uri,
    String failure,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await ref.read(externalLauncherProvider)(uri);
    } catch (_) {}
    if (!opened) messenger.showSnackBar(SnackBar(content: Text(failure)));
  }

  void _showContact(
    BuildContext context,
    WidgetRef ref,
    KhataPersonRow person,
    String? reminder,
  ) {
    final phone = person.phone!;
    final whatsApp = KhataMessages.whatsAppNumber(phone);
    showActionSheet(
      context,
      title: phone,
      actions: (sheetContext) => [
        ActionSheetTile(
          icon: Icons.call_outlined,
          label: 'Call',
          onTap: () {
            Navigator.pop(sheetContext);
            _launch(
              context,
              ref,
              KhataMessages.callUri(phone),
              'No app on this phone can make calls.',
            );
          },
        ),
        ActionSheetTile(
          icon: Icons.chat_outlined,
          label: 'WhatsApp',
          subtitle: whatsApp == null ? 'Not a valid mobile number' : null,
          enabled: whatsApp != null,
          onTap: () {
            Navigator.pop(sheetContext);
            _launch(
              context,
              ref,
              KhataMessages.whatsAppUri(whatsApp!),
              'WhatsApp could not be opened.',
            );
          },
        ),
        if (reminder != null && whatsApp != null)
          ActionSheetTile(
            icon: Icons.notifications_active_outlined,
            label: 'Send reminder on WhatsApp',
            onTap: () {
              Navigator.pop(sheetContext);
              _launch(
                context,
                ref,
                KhataMessages.whatsAppUri(whatsApp, text: reminder),
                'WhatsApp could not be opened.',
              );
            },
          ),
      ],
    );
  }

  void _sendReminder(
    BuildContext context,
    WidgetRef ref,
    KhataPersonRow person,
    String reminder,
  ) {
    final whatsApp = person.phone == null
        ? null
        : KhataMessages.whatsAppNumber(person.phone!);
    if (whatsApp == null) {
      ref.read(textSharerProvider)(reminder);
      return;
    }
    showActionSheet(
      context,
      title: 'Send reminder',
      actions: (sheetContext) => [
        ActionSheetTile(
          icon: Icons.chat_outlined,
          label: 'WhatsApp',
          subtitle: person.phone,
          onTap: () {
            Navigator.pop(sheetContext);
            _launch(
              context,
              ref,
              KhataMessages.whatsAppUri(whatsApp, text: reminder),
              'WhatsApp could not be opened.',
            );
          },
        ),
        ActionSheetTile(
          icon: Icons.share_outlined,
          label: 'Other apps',
          subtitle: 'SMS, email and more',
          onTap: () {
            Navigator.pop(sheetContext);
            ref.read(textSharerProvider)(reminder);
          },
        ),
      ],
    );
  }

  Future<void> _shareStatement(
    BuildContext context,
    WidgetRef ref,
    KhataPersonRow person,
    List<KhataEntryItem> entries,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repayments = await ref
          .read(khataRepositoryProvider)
          .activeRepayments(personId: person.id);
      await ref.read(textSharerProvider)(
        KhataMessages.statement(
          name: person.name,
          entries: entries,
          repayments: repayments,
          today: ref.read(todayProvider),
        ),
        subject: 'MyKhata statement: ${person.name}',
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Statement could not be shared.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final person = ref.watch(khataPersonProvider(personId));
    final entries = ref.watch(khataEntriesProvider(personId));
    final summaries = ref.watch(khataPeopleSummariesProvider);
    final hidden = ref.watch(amountsHiddenProvider);
    final scheme = Theme.of(context).colorScheme;
    final summary = summaries.valueOrNull
        ?.where((s) => s.person.id == personId)
        .firstOrNull;
    final row = person.valueOrNull;
    final entryItems = entries.valueOrNull ?? const <KhataEntryItem>[];
    final net = summary?.netPaise ?? 0;
    final hasOpen = entryItems.any((item) => !item.isSettled);
    final settlements =
        ref.watch(khataSettlementsProvider(personId)).valueOrNull ??
        const <KhataSettlementSummary>[];
    final today = ref.watch(todayProvider);
    // A reminder asks for what they owe you after netting off what you owe.
    final reminder = row == null || net <= 0
        ? null
        : KhataMessages.reminder(
            name: row.name,
            owedPaise: net,
            dueDate: KhataMessages.earliestDueDate(entryItems),
            today: today,
          );
    final receivable = summary?.receivablePaise ?? 0;
    final payable = summary?.payablePaise ?? 0;
    final canSettle = receivable > 0 && payable > 0;
    final latest = summary != null && summary.isSettled
        ? settlements.firstOrNull
        : null;
    String money(int paise) =>
        hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(paise);

    return Scaffold(
      floatingActionButton: row == null
          ? null
          : AddTransactionFab(
              key: const ValueKey('person-details-add-entry'),
              tooltip: 'Add entry',
              onPressed: () =>
                  context.push('/khata/entries/new?personId=$personId'),
            ),
      appBar: AppBar(
        title: Text(row?.name ?? 'Person'),
        actions: [
          if (row != null)
            IconButton(
              tooltip: 'Person actions',
              onPressed: () => _showMenu(
                context,
                ref,
                row,
                (entries.valueOrNull ?? const []).isNotEmpty,
              ),
              icon: const Icon(Icons.more_vert_rounded),
            ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: person.when(
        loading: () => const SkeletonList(rows: 5),
        error: (error, stack) => ScreenErrorState(
          message: 'Person could not be loaded.',
          onRetry: () => ref.invalidate(khataPersonProvider(personId)),
        ),
        data: (row) {
          if (row == null) {
            return const Center(
              child: EmptyState(
                title: 'Person not found',
                message: 'They may have been removed.',
                icon: Icons.person_off_outlined,
              ),
            );
          }
          final addPayment = hasOpen
              ? () => context.push('/khata/people/$personId/repay')
              : null;
          final secondary = <Widget>[
            if (canSettle && addPayment != null)
              OutlinedButton.icon(
                key: const ValueKey('person-details-record-payment'),
                onPressed: addPayment,
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: const Text('Add payment'),
              ),
            if (reminder != null)
              OutlinedButton.icon(
                onPressed: () => _sendReminder(context, ref, row, reminder),
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: const Text('Send reminder'),
              ),
            if (entryItems.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => _shareStatement(context, ref, row, entryItems),
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: const Text('Statement'),
              ),
          ];
          final settleCaption = hidden
              ? net == 0
                    ? 'Clears both sides and marks every open entry Settled.'
                    : 'Adjusts what you owe each other, then '
                          '${net < 0 ? 'you pay' : '${row.name} pays you'} the difference.'
              : net == 0
              ? 'Clears ${money(receivable)} against ${money(payable)} and '
                    'marks ${summary!.openEntries == 2 ? 'both entries' : 'all ${summary.openEntries} entries'} Settled.'
              : 'Adjusts ${money(receivable < payable ? receivable : payable)} each way, then '
                    '${net < 0 ? 'you pay' : '${row.name} pays you'} the ${money(net.abs())} difference.';
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              AppSpacing.xl + 72,
            ),
            children: [
              _PersonHero(
                person: row,
                summary: summary,
                hidden: hidden,
                onPhoneTap: row.phone == null
                    ? null
                    : () => _showContact(context, ref, row, reminder),
              ),
              if (summary != null && summary.isEvenButOpen) ...[
                const SizedBox(height: AppSpacing.sm + 4),
                KhataInfoCard(
                  key: const ValueKey('person-details-even-open'),
                  color: AppColors.warning,
                  textColor: scheme.warningText,
                  icon: Icons.error_outline_rounded,
                  title: '${summary.openEntries} entries are still open',
                  text: summary.openEntries == 2
                      ? 'Each side cancels out, but neither entry is cleared '
                            'until you settle up.'
                      : 'Each side cancels out, but none of them is cleared '
                            'until you settle up.',
                ),
              ],
              if (latest != null) ...[
                const SizedBox(height: AppSpacing.sm + 4),
                _LatestSettlementCard(
                  settlement: latest,
                  today: today,
                  hidden: hidden,
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: _EntryAction(
                      label: 'You gave',
                      caption: 'Lent money',
                      icon: Icons.north_east_rounded,
                      color: scheme.positiveText,
                      onTap: () => context.push(
                        '/khata/entries/new?personId=$personId&direction=$khataLent',
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: _EntryAction(
                      label: 'You got',
                      caption: 'Borrowed money',
                      icon: Icons.south_west_rounded,
                      color: scheme.negativeText,
                      onTap: () => context.push(
                        '/khata/entries/new?personId=$personId&direction=$khataBorrowed',
                      ),
                    ),
                  ),
                ],
              ),
              if (canSettle) ...[
                const SizedBox(height: AppSpacing.sm),
                PrimaryButton(
                  key: const ValueKey('person-details-settle-up'),
                  label: net == 0
                      ? 'Settle up · nothing to pay'
                      : hidden
                      ? 'Settle up'
                      : 'Settle up ${money(net.abs())}',
                  icon: Icons.swap_horiz_rounded,
                  gradient: AppColors.heroGradient,
                  onPressed: () =>
                      context.push('/khata/people/$personId/settle'),
                ),
                Text(
                  settleCaption,
                  textAlign: TextAlign.center,
                  semanticsLabel: maskedAmountSemantics(settleCaption),
                  style: AppTypography.metadata.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ] else if (addPayment != null) ...[
                const SizedBox(height: AppSpacing.sm),
                PrimaryButton(
                  key: const ValueKey('person-details-record-payment'),
                  label: 'Add payment',
                  icon: Icons.payments_outlined,
                  gradient: AppColors.heroGradient,
                  onPressed: addPayment,
                ),
              ],
              // Two outlined actions per row.
              for (var i = 0; i < secondary.length; i += 2) ...[
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(child: secondary[i]),
                    if (i + 1 < secondary.length) ...[
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(child: secondary[i + 1]),
                    ],
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              _LedgerSection(
                personId: personId,
                personName: row.name,
                entries: entries,
                settlements: settlements,
                hidden: hidden,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Entries, or the settlements list when the Settlements chip is picked.
class _LedgerSection extends ConsumerStatefulWidget {
  const _LedgerSection({
    required this.personId,
    required this.personName,
    required this.entries,
    required this.settlements,
    required this.hidden,
  });

  final String personId;
  final String personName;
  final AsyncValue<List<KhataEntryItem>> entries;
  final List<KhataSettlementSummary> settlements;
  final bool hidden;

  @override
  ConsumerState<_LedgerSection> createState() => _LedgerSectionState();
}

class _LedgerSectionState extends ConsumerState<_LedgerSection> {
  bool _showSettlements = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final settlements = widget.settlements;
    final showSettlements = _showSettlements && settlements.isNotEmpty;
    final hidden = widget.hidden;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (settlements.isEmpty)
          const SectionHeader(title: 'Ledger')
        else
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              CategoryChip(
                key: const ValueKey('person-details-entries-chip'),
                label: 'Entries',
                icon: Icons.receipt_long_outlined,
                selected: !showSettlements,
                onTap: () => setState(() => _showSettlements = false),
              ),
              CategoryChip(
                key: const ValueKey('person-details-settlements-chip'),
                label: 'Settlements · ${settlements.length}',
                icon: Icons.swap_horiz_rounded,
                selected: showSettlements,
                onTap: () => setState(() => _showSettlements = true),
              ),
            ],
          ),
        const SizedBox(height: AppSpacing.sm),
        if (showSettlements)
          AppCard(
            key: const ValueKey('person-details-settlements'),
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, settlement) in settlements.indexed) ...[
                  if (index > 0) const Divider(height: 1, indent: 68),
                  _SettlementTile(settlement: settlement, hidden: hidden),
                ],
              ],
            ),
          )
        else
          widget.entries.when(
            loading: () =>
                const SkeletonList(rows: 3, padding: EdgeInsets.zero),
            error: (error, stack) => ScreenErrorState(
              message: 'Entries could not be loaded.',
              onRetry: () =>
                  ref.invalidate(khataEntriesProvider(widget.personId)),
            ),
            data: (items) {
              if (items.isEmpty) {
                return AppCard(
                  child: EmptyState(
                    title: 'No entries yet',
                    message:
                        'Add money you gave to or got from ${widget.personName}.',
                    icon: Icons.receipt_long_outlined,
                  ),
                );
              }
              final open = items.where((item) => !item.isSettled).toList();
              final settled = items.where((item) => item.isSettled).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (open.isNotEmpty) _EntryGroup(items: open, hidden: hidden),
                  if (settled.isNotEmpty) ...[
                    if (open.isNotEmpty) const SizedBox(height: AppSpacing.md),
                    Padding(
                      padding: const EdgeInsets.only(
                        left: AppSpacing.xs,
                        bottom: AppSpacing.sm,
                      ),
                      child: Text(
                        'SETTLED',
                        style: AppTypography.metadata.copyWith(
                          color: scheme.onSurfaceVariant,
                          letterSpacing: 1,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    _EntryGroup(items: settled, hidden: hidden),
                  ],
                ],
              );
            },
          ),
      ],
    );
  }
}

/// "Paid ₹400 · ₹600 adjusted · 3 entries" style summary parts.
String _settlementParts(
  KhataSettlementSummary settlement,
  bool hidden, {
  bool adjustedFirst = false,
}) {
  String money(int paise) =>
      hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(paise);
  final cash = settlement.cashPaise > 0
      ? '${settlement.cashDirection == khataLent ? 'Received' : 'Paid'} ${money(settlement.cashPaise)}'
      : null;
  final adjusted = settlement.adjustedPaise > 0
      ? adjustedFirst
            ? 'Adjusted ${money(settlement.adjustedPaise)}'
            : '${money(settlement.adjustedPaise)} adjusted'
      : null;
  final count = settlement.entryCount == 1
      ? '1 entry'
      : '${settlement.entryCount} entries';
  return [
    ...adjustedFirst ? [adjusted, cash] : [cash, adjusted],
    count,
  ].nonNulls.join(' · ');
}

class _LatestSettlementCard extends StatelessWidget {
  const _LatestSettlementCard({
    required this.settlement,
    required this.today,
    required this.hidden,
  });

  final KhataSettlementSummary settlement;
  final int today;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final date = DateOnly.format(settlement.date);
    final subtitle = _settlementParts(settlement, hidden);
    return AppCard(
      key: const ValueKey('person-details-latest-settlement'),
      padding: const EdgeInsets.all(AppSpacing.sm + 4),
      onTap: () =>
          context.push('/khata/settlements/${settlement.settlementId}'),
      child: Row(
        children: [
          const IconBadge(
            icon: Icons.swap_horiz_rounded,
            color: AppColors.primary,
            size: 36,
            iconSize: 18,
          ),
          const SizedBox(width: AppSpacing.sm + 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  settlement.date == today
                      ? 'Settled today'
                      : 'Last settlement · ${date.substring(0, date.length - 5)}',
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
          Text(
            'Details',
            style: AppTypography.button.copyWith(color: scheme.primary),
          ),
        ],
      ),
    );
  }
}

class _SettlementTile extends StatelessWidget {
  const _SettlementTile({required this.settlement, required this.hidden});

  final KhataSettlementSummary settlement;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtitle = _settlementParts(settlement, hidden, adjustedFirst: true);
    return MergeSemantics(
      child: InkWell(
        onTap: () =>
            context.push('/khata/settlements/${settlement.settlementId}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + 4,
          ),
          child: Row(
            children: [
              const IconBadge(
                icon: Icons.swap_horiz_rounded,
                color: AppColors.primary,
                size: 40,
                iconSize: 19,
              ),
              const SizedBox(width: AppSpacing.sm + 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Settled ${DateOnly.format(settlement.date)}',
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
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonHero extends StatelessWidget {
  const _PersonHero({
    required this.person,
    required this.summary,
    required this.hidden,
    this.onPhoneTap,
  });

  final KhataPersonRow person;
  final KhataPersonSummary? summary;
  final bool hidden;

  /// Opens Call / WhatsApp for the phone number.
  final VoidCallback? onPhoneTap;

  @override
  Widget build(BuildContext context) {
    final net = summary?.netPaise ?? 0;
    final evenOpen = summary?.isEvenButOpen ?? false;
    final allSettled = net == 0 && !evenOpen;
    final base = personColor(person);
    // Light person colours get dark text and a lighter gradient so both ends
    // keep AA contrast; dark ones keep white text on a darker gradient.
    // Even-but-open and all-settled use fixed dark gradients with white text.
    final fg = net == 0 ? Colors.white : readableOn(base);
    final light = fg != Colors.white;
    return GradientCard(
      colors: allSettled
          ? AppColors.settledGradient
          : evenOpen
          ? AppColors.evenOpenGradient
          : light
          ? [base, Color.lerp(base, Colors.white, .15)!]
          : [Color.lerp(base, Colors.black, .18)!, base],
      padding: const EdgeInsets.all(AppSpacing.md + 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: fg, width: 2),
                ),
                child: PersonAvatar(
                  name: person.name,
                  color: fg.withValues(alpha: .22),
                  size: 48,
                  foreground: fg,
                ),
              ),
              const SizedBox(width: AppSpacing.sm + 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      person.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.sectionTitle.copyWith(color: fg),
                    ),
                    if (person.phone != null)
                      Semantics(
                        button: true,
                        label: 'Call or WhatsApp ${person.phone}',
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: onPhoneTap,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: AppSpacing.touchTarget - 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.call_outlined,
                                  size: 15,
                                  color: fg.withValues(alpha: .9),
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Text(
                                  person.phone!,
                                  style: AppTypography.supporting.copyWith(
                                    color: fg.withValues(alpha: .9),
                                    decoration: TextDecoration.underline,
                                    decorationColor: fg.withValues(alpha: .6),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              if (allSettled) ...[
                Icon(
                  Icons.check_rounded,
                  size: 14,
                  color: fg.withValues(alpha: .9),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Text(
                allSettled
                    ? 'ALL SETTLED'
                    : evenOpen
                    ? 'EVEN · NOT SETTLED YET'
                    : net > 0
                    ? "YOU'LL GET"
                    : "YOU'LL GIVE",
                style: AppTypography.metadata.copyWith(
                  color: fg.withValues(alpha: .9),
                  letterSpacing: 1,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          AmountText(
            hidden ? hiddenAmountMask : MoneyFormatter.formatPaise(net.abs()),
            style: AppTypography.balance.copyWith(color: fg, fontSize: 30),
          ),
          if (summary != null &&
              summary!.receivablePaise > 0 &&
              summary!.payablePaise > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              hidden
                  ? 'Owes you $hiddenAmountMask · You owe $hiddenAmountMask'
                  : 'Owes you ${MoneyFormatter.formatPaise(summary!.receivablePaise)} · You owe ${MoneyFormatter.formatPaise(summary!.payablePaise)}',
              semanticsLabel: hidden
                  ? 'Owes you amount hidden, you owe amount hidden'
                  : null,
              style: AppTypography.supporting.copyWith(
                color: fg.withValues(alpha: .9),
              ),
            ),
          ],
          if (person.note != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              person.note!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.supporting.copyWith(
                color: fg.withValues(alpha: .9),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EntryAction extends StatelessWidget {
  const _EntryAction({
    required this.label,
    required this.caption,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final String caption;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppCard(
    onTap: onTap,
    padding: const EdgeInsets.all(AppSpacing.sm + 4),
    child: Row(
      children: [
        IconBadge(icon: icon, color: color, size: 36, iconSize: 18),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTypography.fieldValue.copyWith(
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.metadata.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _EntryGroup extends StatelessWidget {
  const _EntryGroup({required this.items, required this.hidden});

  final List<KhataEntryItem> items;
  final bool hidden;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (index, item) in items.indexed) ...[
          if (index > 0) const Divider(height: 1, indent: 68),
          KhataEntryTile(
            item: item,
            hidden: hidden,
            onTap: () => context.push('/khata/entries/${item.entry.id}'),
          ),
        ],
      ],
    ),
  );
}
