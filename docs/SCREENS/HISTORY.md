# History Screen

## Purpose
Show a month-scoped transaction history with search, type selection, Account and Category filters, and access to Transaction Trash.

## Layout
- A compact month pill opens a month picker with month selection and a **Jump to date** action. Jumping scrolls to the selected date or the nearest earlier date containing transactions.
- Monthly Income and Expense summary cards represent the full selected month, independently of search, Account, Category, and type filters.
- Search, Filter, Trash, and the animated All / Expense / Income selector live in a floating, snapping `SliverAppBar`.
- The month pill and monthly summary scroll away with the content.
- When search or any filter is active, show `Showing X of Y transactions`. Both counts use the already-loaded History list; no additional query is issued.
- Transactions are grouped newest-first. Each date group is one shared `AppCard` with an inline, non-sticky heading: Today, Yesterday, or DD MMM YYYY. No pinned or sticky date headers.
- The day heading shows the signed net total using `AmountText`: positive values use `AppColors.positive`, negative values use `AppColors.negative`. Values use Indian grouping and whole rupees.
- Each row uses the shared `CategoryIconBadge` at 34×34, a note/category title, Category · Account metadata, and a signed whole-rupee amount. Scheduled and recurring markers remain visible. Rows have at least a 48px touch target and dividers within the day card.
- The transaction actions menu retains Edit, Duplicate and Copy as new. Deletion remains available only from Transaction Details.
- A Top pill appears after approximately 1.5 viewport heights of scrolling and animates back to the top.
- Existing transaction-row navigation, the Add Transaction FAB, and Open Trash navigation remain available.

## Month and date selection
- The month picker allows selecting a month and year without adding a dependency.
- Jump to date uses Flutter's built-in date picker and scrolls to that date when present, otherwise to the nearest earlier day with transactions.
- The date picker bounds are derived from available transaction dates and today.
- Existing date-range filtering remains available in the Account / Category filter sheet.

## Summary calculation
Income and Expense totals always cover the entire selected month and are independent of search, Account, Category, and type filters. Scheduled future-dated transactions remain excluded from totals until their dates, consistent with existing balance rules.
- Expense progress is zero when monthly income is zero; it must not appear as a full bar merely because expenses are non-zero.
- Hiding amounts also hides progress ratios.

## Filters
Account and Category filters open a bottom sheet. The current selection is highlighted. Clear resets staged selections; Apply commits them. Active date-range, Account, Category, and type filters can be removed individually from chips. Search and type selection retain in-memory filtering behavior.

## Deletion and Trash
- History rows do not expose deletion actions.
- Deletion is available from Transaction Details only. It uses the existing soft-delete operation and offers Undo through the existing restore operation.
- The History Trash destination remains available through the app-bar Trash control. Permanent deletion remains available only in Trash.

## Empty and loading states
- An unfiltered empty History list shows the first-run `No transactions yet` state with Add transaction.
- Empty results caused by search or any active filter show `No matching transactions` with Clear filters. The first-run state must never appear while search or filters are active.
- Initial loading uses the existing built-in animated shimmer. No shimmer dependency is added.

## Data and architecture constraints
- History continues to use the reactive Drift-backed `transactionHistoryProvider` and the existing repository projection.
- Category icon and colour are read from the joined Category row in `TransactionHistoryItem`. Seeded names such as Groceries and Housing & Utilities must resolve to their mapped icons rather than the income/expense arrow fallback.
- No Drift table, schema, migration, repository financial logic, package dependency, or navigation change is introduced.
- `schemaVersion` remains 4.

## Widget-test coverage
- Existing filter sheet, Clear / Apply, removable chips, Trash navigation, search, type selection, and both empty states remain covered.
- Regression coverage verifies Groceries and Housing & Utilities icon resolution through the History projection.
- Date grouping coverage verifies Today / Yesterday labels, signed day net, and positive / negative token colors.
- A phone-sized regression creates seven date groups and verifies rows have non-zero height, are hit-testable, and remain reachable by scrolling and tapping.
- Top pill visibility and return-to-top behavior are covered.
- Zero-income Expense progress is verified as zero.
- The History row regression test verifies that row interactions do not invoke deletion; Transaction Details deletion remains covered separately.
- Any screenshot capture that calls `toImage`, `toByteData`, or writes image files must run inside `tester.runAsync`; do not increase test timeouts to mask screenshot hangs.

## Validation
CI on Flutter 3.47.9 is the validation gate. Do not mark this screen Done until the full workflow is green and the user confirms the APK.
