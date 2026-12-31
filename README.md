# CASTR Budget

CASTR Budget is a local Windows app for running a **50/30/20** household budget with your own categories. The Flutter UI talks to a Rust server that stores one SQLite file on your machine. Nothing is uploaded unless you connect SimpleFIN yourself.

![CASTR Budget dashboard](screenshots/Preview.png)

## The 50/30/20 categories method

A 50/30/20 budget splits take-home income so you do not have to decide the split from scratch every month:

| Share | Bucket | Typical use |
| --- | --- | --- |
| **50%** | Needs | Rent, food, gas, insurance, minimum debt payments |
| **30%** | Wants | Dining out, hobbies, subscriptions you could cut |
| **20%** | Savings | Transfers into savings or investments |

The benefit of 50/30/20 budgeting is that the method **automatically assigns where your income should go**. With categories, you set and track **your own** spending goals inside those three buckets.

In CASTR Budget that looks like this:

- Income for the month is split 50 / 30 / 20 into Needs, Wants, and Savings.
- Under Needs and Wants you add subcategories (Food, Rent, Video Games, …) and give each a planned amount.
- Spending in a subcategory counts against that plan. Leftover in a parent bucket stays **Unassigned** until you give it a subcategory.
- Needs and Wants can **rollover** unused money into the next month. Savings does not rollover: the 20% is a fresh save-this-month target.
- Transfers into a savings or crypto account count toward Savings. Ordinary expenses count toward Needs or Wants when you pick a subcategory.

That mix — automatic 50/30/20 split plus nested categories — is the **50/30/20 Hybrid** budget type in Settings.

## What the app does

### Dashboard

Month totals, spending vs last month, recent activity, net worth, and how far Needs / Wants / Savings are through their shares.

![Dashboard](screenshots/Dashboard.png)

### Budget

The monthly plan: parent buckets, subcategory planned vs actual vs remaining, and week/day slices of the same plan. Open **Budget Settings** from here to change the 50/30/20 split, add categories, set amounts, and turn rollover on or off per subcategory.

![Budget](screenshots/Budget.png)

![Budget settings](screenshots/Budget_Settings.png)

### Activity

Search and filter transactions, add income/expense/transfer, recategorize in bulk, and create **recurring rules** so a payee posts on a schedule.

![Activity](screenshots/Activity.png)

Payee **match rules** (Settings → Transaction Rules) apply a type and category when the payee text contains a phrase. The longest match wins.

![Transaction rules](screenshots/Transaction_Rules.png)

### Accounts

Checking, credit, savings, cash, loans, and crypto. Opening balances feed net worth. Closed accounts stay in history.

![Accounts](screenshots/Accounts.png)

### Banks

Optional [SimpleFIN](https://www.simplefin.org/) import. Paste a Bridge setup token; the server claims it once, stores the access URL, and pulls transactions. Credentials stay on this computer.

![Banks](screenshots/Banks.png)

### Backup

Copy the SQLite file on demand and restore an older copy. Daily snapshots also land under `data/backups` when you run from this repo.

![Backup](screenshots/Backup.png)

## Set this up yourself

### Option A — installer

Build the setup exe (needs [Inno Setup 6](https://jrsoftware.org/isinfo.php): `winget install JRSoftware.InnoSetup`):

```
powershell -ExecutionPolicy Bypass -File scripts\package-windows.ps1
```

Output: `dist\CASTR_Budget_Setup_1.0.0.exe`. The wizard asks for an install folder and an optional desktop shortcut. A packaged copy stores `budget.db` in `%APPDATA%\CASTR_Budget`. It does not copy someone else’s live database.

### Option B — from this repository

You need [Rust](https://rustup.rs/) and [Flutter](https://docs.flutter.dev/get-started/install/windows) (this project used Flutter under `C:\src\flutter`). Windows plugin builds need **Developer Mode** so Flutter can create symlinks: `start ms-settings:developers`.

From the repository root:

```
cargo build -p server
```

From `apps/app`:

```
flutter run -d windows
```

Or run `scripts/run-desktop.ps1`. The UI starts `server.exe` if nothing is already listening on `http://127.0.0.1:8787`. In this tree the database is `data/budget.db`.

Release runner only (no installer):

```
cd E:\Apps\Budget
cargo build -p server --release
cd apps\app
flutter build windows --release
```

That writes `apps\app\build\windows\x64\runner\Release\CASTR_Budget.exe` with `server.exe` beside it. Close the app before rebuilding.

### First launch

1. Add at least one **account** (Accounts → Account). Checking is enough to start.
2. Add **income** and **expenses** on Activity. Expenses may stay Uncategorized until you add subcategories under Needs or Wants in Budget Settings.
3. Optionally connect SimpleFIN on Banks, or add payee match rules so imports categorize themselves.

### Server environment

| Variable | Default | Purpose |
| --- | --- | --- |
| `BUDGET_BIND` | `127.0.0.1` | Address the server listens on |
| `BUDGET_PORT` | `8787` | Port |
| `BUDGET_DATA_DIR` | `data` | Directory that contains `budget.db` |
| `BUDGET_PASSWORD` | empty | Required when the bind address is not localhost |

`GET /health` returns `{"status":"ok"}` and does not need the password. Other routes do, when a password is set (`Authorization: Bearer <password>`).
