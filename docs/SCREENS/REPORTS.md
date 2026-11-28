# Reports

Reports has two views. **Detailed** is the existing view with date, account and
category filters, cash flow charts, category and account breakdowns, and
transaction drill-down. It remains the default for existing users.

**Simple** provides a Month, Year, or All time period selector, an account
filter and export shortcut, an Expenses / Income / Balance summary, and a
Spending by category table. The same category section is available in Month,
Year, and All time. It lists every category, supports Spending / Income
selection, and uses the same report calculations as Detailed while respecting
Hide amounts. The calendar, week/month/year tables, and tap-a-day sheet are
deferred.

The selected view is stored in `app_settings` under `reports.view_mode` with
values `simple` and `detailed`. When no value exists, Reports opens in Detailed.
