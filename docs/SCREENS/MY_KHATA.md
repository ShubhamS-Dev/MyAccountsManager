# MyKhata Screens

Independent lending and borrowing ledger. Nothing on these screens reads or changes Accounts, Account balances or income/expense totals.

## Terms
- You gave (`lent`): the person owes you. Emerald, shown as "You'll get".
- You got (`borrowed`): you owe the person. Rose, shown as "You'll give".
- Outstanding: entry amount minus payments, including amounts adjusted by a settlement. Settled when it reaches zero.
- Adjusted: an amount cancelled against entries in the other direction by Settle up. Never called "offset" in the app.

## Data rules for settlements
- Settle up works on one person in one database transaction. It adjusts the smaller side total against the other side, oldest entries first on both sides, then records the remaining net as a cash payment against the larger side, oldest first. Only open entries dated on or before the payment date count.
- Every row a settlement writes shares one settlement id, so it can be viewed and undone together. Undo is always allowed, unless the extra entry it created already has payments (or a later settlement used it: undo that one first).
- The note is saved with the cash part, or with the adjustment when nothing is paid in cash.
- The extra entry a settlement creates cannot be edited, topped up or deleted; it changes only by undoing the settlement. It can still be paid.
- A payment that belongs to a settlement cannot be removed on its own, and its entries cannot be deleted, topped up or have their amount changed until the settlement is undone.
- An entry's date cannot be moved after its first payment.
- Statements print each settlement as one block (date, "Adjusted ₹X:" with each entry's adjusted amount, "Against entry total:" (or "totals:") with each other-side entry's full amount, and the cash part). CSV exports mark adjustment rows `Adjusted`.

## MyKhata tab
- Hero: net position (signed), You'll get and You'll give totals, shared amount privacy toggle.
- People list with avatar initials, open/settled summary and net label. A person whose sides cancel out but still has open entries shows the neutral pill "Even · not settled", never "Settled". Search by name or phone; All / Open / Settled filter.
- Empty state with Add person; no-results state with Show everyone.
- The shell FAB on this tab opens Add Khata Entry (tooltip "Add khata entry").

## Person Details (`/khata/people/:id`)
- Hero label: YOU'LL GET (net > 0), YOU'LL GIVE (net < 0), ALL SETTLED with a check on the dark emerald gradient (net 0, nothing open), or EVEN · NOT SETTLED YET on the warm gradient (net 0, entries open). "Owes you ₹X · You owe ₹Y" shows whenever both sides are open.
- Even but open: a warning card under the hero, "N entries are still open. Each side cancels out, but neither entry is cleared until you settle up."
- Fully settled with at least one settlement: a card "Settled today" (or "Last settlement · DD MMM") with "Paid ₹400 · ₹600 adjusted · 3 entries" and a Details link to the latest settlement.
- "You gave" and "You got" tiles open Add Khata Entry pre-filled.
- Both sides open: primary "Settle up ₹400" (or "Settle up · nothing to pay" at net 0) with a caption such as "Adjusts ₹600 each way, then you pay the ₹400 difference." Add payment and Statement are outlined below it. Only one side open: Add payment is the primary button and there is no Settle up.
- Send reminder shows only when they owe you on the net, and the message uses the net amount.
- Ledger grouped into open and settled entries. Open rows show "To get" / "To give", or "₹Z to get" / "₹Z to give" once part-paid; Overdue keeps its pill. Settled rows show "Received in full" (you gave) or "Paid in full" (you got).
- With at least one settlement the Ledger heading becomes two chips, Entries (default) and "Settlements · N". Settlements lists "Settled DD MMM YYYY" rows with "Adjusted ₹600 · Paid ₹400 · 3 entries" (Received when they paid); a row opens Settlement detail.
- Menu: Edit person; Remove person (enabled only when there are no entries).

## Settle up (`/khata/people/:id/settle`)
- Clears both directions with one person in one step. The amount both sides cancel (the smaller side) is Adjusted, oldest entries first on each side; the difference is paid in cash against the larger side, oldest first.
- Math card: "<Name> owes you · to get", "You owe <Name> · to give", then "You pay <Name>", "<Name> pays you" or "Nothing to pay" with the net.
- When both sides are open and differ, a switch (on by default) "Adjust the ₹X <Name> owes you" or "Adjust the ₹X you owe <Name>". Off: nothing is adjusted; the total row and the amount default to the larger side's total, paid against that side, and the smaller side stays open for Add payment. Equal sides can only be cleared by adjusting, so the switch is hidden. Save is disabled while the settlement would change nothing.
- "What happens to each entry" previews every affected entry: "You got · ₹600 adjusted + ₹400 paid" and a Settled or "₹Z to give" / "₹Z to get" pill. It updates live with the amount, the switch and the date.
- Amount "You pay now" / "<Name> pays you now", prefilled with the net (the larger side's total when Adjust is off) and hidden when the net is 0. With amounts hidden the field is not pre-filled: it stays empty with the hint "Leave empty to settle full amount", the button reads "Settle full amount · Paid to <Name>" (or "Received from"), and saving it empty pays the full amount. A typed amount switches the button back to "Settle · ...". Date "Paid on" / "Received on" (oldest open entry to today); only entries dated on or before it count, with an "As of <date>" caption when it is not today. Optional note.
- Sticky caption: "After saving, <Name>'s balance is ₹0 and 3 entries are marked Settled. You can undo it." Button: "Settle ₹400 · Paid to <Name>", "Settle ₹300 · Received from <Name>" or "Settle up · nothing to pay".
- More than the net: a dialog "More than you owe" (or "More than <Name> owes you") explains the extra becomes a new entry in the other direction, with "Back to edit" and "Settle with new entry of ₹100".
- On save: SnackBar "Settled with <Name> · ₹400 paid" (or received, or no amount when hidden or nothing was paid; "Settled, extra saved as a new entry" with an extra) and Undo.
- Nothing open: "Nothing to settle".

## Settlement detail (`/khata/settlements/:id`)
- Top card: date and cash note, "<Name> owed you · N entries", "You owed <Name> · N entries", and "Paid to <Name>" / "Received from <Name>" / "Nothing to pay".
- One group per side, "<Name> owed you · ₹600 adjusted" and "You owed <Name> · ₹1,000 cleared". Rows show the entry, how it was cleared and an Adjusted, Settled or still-open pill, and open Entry details. An extra entry is listed under "Extra entry".
- An info note in plain words, for example "The ₹600 Test owed you was cancelled against ₹600 of the ₹1,000 you owed on “Teshto”. You paid the remaining ₹400."
- "Undo settlement" (confirmation) removes every row of the settlement and the extra entry. It is refused, with the reason shown, only when the extra entry already has payments. Missing id: "Settlement not found".

## Add/Edit Person (`/khata/people/new`, `/khata/people/:id/edit`)
Name (required), phone, note, colour, with a live avatar preview.

## Add/Edit Khata Entry (`/khata/entries/new`, `/khata/entries/:id/edit`)
Order: direction selector, Person, Date, Note, Amount, optional Due date. In edit mode, person and direction are fixed, and the amount must stay above what has been repaid.

## Entry Details (`/khata/entries/:id`)
- App bar "Entry details" with Edit and Delete icons while the entry is open. Delete is disabled once it has payments ("Undo or remove its payments first").
- Header: "<Name> owes you" / "You owe <Name>" with what is still due and a To get / To give pill (Overdue too when late), or "Received in full" / "Paid in full" with the total once settled. Progress bar with "Received ₹X" / "Paid ₹X" of the total.
- When the person has open entries in the other direction, a tinted card such as "Test also owes you ₹600 · Settle up to adjust it and pay only ₹400." opens Settle up.
- Open entries: primary "Received from <Name>" / "Paid to <Name>", then a full-width "Add more to this entry" (top-up dialog).
- Details card: Person, Type, Date, Due date, Note.
- Payments: cash rows show a signed amount (+₹200 Received, −₹400 Paid) with "<date> · <note or Received from / Paid to <Name>>". Adjusted rows show the amount, an Adjusted pill and "<date> · Against “Testing” ₹500 and “Test” ₹100" (two named, then "and N more"). Rows from a settlement open it and have no remove button; plain payments keep the remove rule (on a settled entry only the latest).
- Part of a settlement: a card "Part of a settlement on DD MMM · It also settled N other entries with <Name>." with View. Settled entries are locked; the footnote says to open the settlement to undo it, or to remove the latest payment when the last payment was a plain one.
- Empty: "No payments received yet" / "No payments made yet".

## Add payment (`/khata/entries/:id/repay`, `/khata/people/:id/repay`)
- Title "Received from <Name>" / "Paid to <Name>" for one entry; "Add payment" for a person (with They paid you / You paid them when both directions are open).
- Header "<Name> is paying you back" / "You are paying <Name> back" with "₹X to get" / "₹X to give" (person level: "across N entries").
- When the person has open entries in the other direction, a Settle up banner as on Entry details.
- Amount with Full and Half shortcuts. Once an amount is typed, an After saving card shows "This entry" (old due amount struck through, then the new amount or Settled; entry level only) and "Balance with <Name>" (for example "You'll give ₹400 → ₹0"). If both sides would still be open at a zero balance it adds "₹600 each way would still be open. Use Settle up to clear them together." The How this is applied rows (person level) and the extra line follow.
- An amount above what is due is not rejected: the user confirms it, everything due is settled oldest first, and the extra is saved as a new entry in the opposite direction. Undo is offered after saving.
- Date "Received on" / "Paid on", not before the oldest eligible entry. Optional note. Save reads "Save payment" until a valid amount is typed, then "Save · Received ₹X" / "Save · Paid ₹X" (no amount when amounts are hidden).

## Wording
The app never shows "repay", "repayment", "outstanding", "record" or "offset" on MyKhata screens it owns; it says payment, to get / to give, Add payment and Adjusted. Class, table and route names keep their original names.

## Deferred
Installment schedules, reopening settled entries, a MyKhata Trash UI, attachments, and reports.
