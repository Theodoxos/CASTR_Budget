---
name: "50/30/20 Envelope"
overview: "Add a sixth budget type that splits income with 50/30/20 percentages, then lets you assign dollar envelopes inside Needs, Wants, and Savings. Nested assignments can exceed a bucket, and leftover can carry forward per category."
todos:
  - id: "parse-defaults"
    content: "Accept fifty_thirty_twenty_envelope; apply 50/30/20 rules + envelope carry defaults"
    status: pending
  - id: "summary-nested"
    content: "Summary: parent percentages, nested envelope lines grouped by bucket, leftover may be negative, inherit unsaved months"
    status: pending
  - id: "settings-ui"
    content: "Settings: type label, percent rules, nested carry, add child under a bucket"
    status: pending
  - id: "budget-ui"
    content: "Budget: bucket cards with left-to-allocate and nested This month amount cards"
    status: pending
  - id: "tests-docs"
    content: "DB tests for split, over-assign, inherit, carry; requirements subsection"
    status: pending
isProject: true
---

# 50/30/20 Envelope budget type

New type slug: `fifty_thirty_twenty_envelope`, label **50/30/20 Envelope**. It keeps the existing 50/30/20 percentage rules and uses envelope dollar plans on **child** categories that point at Needs, Wants, or Savings.

Plain 50/30/20 already rolls Groceries spending into Needs via `budget_category_id`, but Groceries has no dollar plan. Envelope assigns dollars with no percentage buckets. This type is both: Needs is 50% of income; you then assign `$1000` to Groceries inside that bucket.

```mermaid
flowchart TD
  income[Month income] --> needs["Needs 50%"]
  income --> wants["Wants 30%"]
  income --> savings["Savings 20%"]
  needs --> groceries["Groceries this month $1000"]
  needs --> rent["Rent this month"]
  needs --> leftover["Left in Needs"]
```

## Rules

- Top-level percentages work like 50/30/20: defaults Needs 50% spending, Wants 30% spending, Savings 20% savings; they must add to 100%; monthly dollars are percentage of that month’s income (nearest cent, last category absorbs the leftover).
- Nested categories point at one of those buckets (`budget_category_id`). Transactions stay on the nested name (Groceries). Actuals roll up to the parent for the 50/30/20 met check.
- Nested **this month** amounts live in `budget_lines`, same as Envelope. Unsaved months inherit the latest prior assignment (`period <=`).
- **Left in a bucket** = that bucket’s percentage plan minus the sum of nested **this month** assignments. That leftover **may go negative** (same as Envelope today).
- Carry leftover is **optional per nested category, on by default**. Last month / this month / total match Envelope. Parents do not carry; the 50/30/20 dollars reset from that month’s income.
- Savings keeps the existing transfer-to-marked-accounts actual. Nested categories under Savings are still spending envelopes funded from the 20% pool (sinking funds).
- Income for the percentage split matches 50/30/20 (all income). Nested leftover is against those percentage dollars, not a second income pool.

## Data and API

No new tables. Reuse `allocation_rules`, `budget_lines`, `categories.budget_category_id`, `categories.carry_over`.

Accept the slug in [`parse_budget_type`](crates/db/src/lib.rs):

```2421:2427:crates/db/src/lib.rs
fn parse_budget_type(value: &str) -> Result<String, DbError> {
    match value {
        "fifty_thirty_twenty" | "envelope" | "pay_yourself_first" | "no_budget" | "zero_based" => {
            Ok(value.to_string())
        }
```

`apply_budget_type_defaults`: same Needs/Wants/Savings rules as 50/30/20, and set `carry_over = 1` on expense categories (Envelope). Switching types still replaces allocation rules; do not PUT `budget_type` in unrelated tests.

Summary changes in [`Db::summary`](crates/db/src/lib.rs) / [`summary_rules`](crates/db/src/lib.rs):

- Parent rules: same planned/actual/met as 50/30/20.
- `envelopes`: only nested expense categories (`budget_category_id` is set). Include parent id in the JSON (add `budget_category_id` on `EnvelopeLine` so the UI can group).
- Per-bucket leftover can sit on each parent rule as extra fields (`assigned_cents`, `unallocated_cents`) or a small nested list; prefer fields on the parent rule plus grouped envelopes so Flutter does not recompute money.
- `assignment_check` is not a single file-wide cap. Skip the global Envelope/zero-based check for this type.
- Weekly/daily shares: parents use percentage planned; nested envelopes use **total** (carry + this month), same as Envelope.

Create/update category: nested categories must point at a 50/30/20 rule category, not at another nested category.

## App UI

[`budgetTypes`](apps/app/lib/screens.dart) gets the sixth entry.

**Settings:** same percentage editors and savings account marking as 50/30/20, plus Envelope-style carry switches **for nested categories only**. Add nested category: name + parent bucket.

**Budget screen:** one card per bucket (percent, planned, actual, met/missed, **left to allocate**). Under each, nested `_AmountCard`s (Last month / This month / Total / Actual). Add category from Budget, choosing which bucket.

**Transactions:** expense picker lists the three buckets and their children (same idea as today’s 50/30/20 ordering).

[`saveBudgetSettings`](apps/app/lib/store.dart): treat this type like 50/30/20 for replacing allocation rules, and like Envelope for writing `carry_over`.

## Tests (isolated DB)

- Type is accepted; defaults are 50/30/20 plus carry-on.
- Needs planned is 50% of income; Groceries this-month `$1000` leaves Needs unallocated = Needs plan − 1000.
- Nested assignments may exceed the bucket.
- Unsaved next month inherits Groceries assignment.
- Carry leftover on Groceries; carry-off zeros last month.
- Parent actual includes Groceries spending.

Do not switch the running file’s budget type while verifying. Use a test database / a second settings path if a UI check is needed.

## Docs

Add a **50/30/20 Envelope** subsection under budget types in [`documents/requirements.md`](documents/requirements.md). Leave the five existing types unchanged.
