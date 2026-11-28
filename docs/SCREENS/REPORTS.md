# Reports

Reports has two views. **Detailed** is the existing view with date, account and
category filters, cash flow charts, category and account breakdowns, and
transaction drill-down. It remains the default for existing users.

**Simple** provides a Month, Year, or All time period selector, an account
filter and export shortcut, and an Expenses / Income / Balance summary. Its
totals use the same report aggregation rules as Detailed and respect Hide
amounts. This step establishes the summary and period navigation. The calendar,
week/month/year tables, category table, and tap-a-day sheet are deferred.

The selected view is stored in `app_settings` under `reports.view_mode` with
values `simple` and `detailed`. When no value exists, Reports opens in Detailed.
