# Reports

Reports has two views. **Detailed** is the existing view with date, account and
category filters, cash flow charts, category and account breakdowns, and
transaction drill-down. It remains the default for existing users.

**Simple** provides a Month, Year, or All time period selector, an account
filter and export shortcut, an Expenses / Income / Balance summary, and a
Spending by category table. The same category section is available in Month,
Year, and All time. It lists every category, supports Spending / Income
selection, and uses the same report calculations as Detailed while respecting
Hide amounts. Month also shows a Sunday-first day calendar and week-by-week
income, expense, and balance table. Tapping a past or current day, week, or
category opens a transaction sheet scoped to the current report period and
account. The sheet shows matching transactions largest first, with no History
filters; tapping a transaction opens its details. Future dates are excluded
from report totals and cannot be opened.

The displayed Month and Year are tappable. Their upward-opening pickers allow
jumping directly to an available month or year, bounded by transaction history
and today. Category percentage columns identify the denominator as `Expense %`
or `Income %` according to the selected category type.

The selected view is stored in `app_settings` under `reports.view_mode` with
values `simple` and `detailed`. When no value exists, Reports opens in Detailed.
