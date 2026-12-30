use std::collections::{HashMap, HashSet};

use budget_core::{
    account_balance, advance_recurring_on, allocate_percentages, carry_forward, current_period, evaluate_rule,
    month_shares, months_inclusive, nearest_percent, net_worth, normalize_payee, parse_currency, parse_iso_date,
    parse_crypto_amount, parse_period, period_bounds, today_iso, validate_transaction, AccountKind, Cadence,
    CategoryKind,
    CoreError,
    PlanRole, TxDraft, TxEffect, TxKind, Weekday,
};
use rusqlite::{params, Connection, OptionalExtension};
use std::path::{Path, PathBuf};
use serde::Serialize;
use thiserror::Error;
use uuid::Uuid;

#[derive(Debug, Error)]
pub enum DbError {
    #[error("{0}")]
    Message(String),
    #[error(transparent)]
    Sql(#[from] rusqlite::Error),
}

impl From<CoreError> for DbError {
    fn from(value: CoreError) -> Self {
        Self::Message(value.to_string())
    }
}

pub const BEFORE_RESTORE_ID: &str = "before-restore";

pub struct Db {
    conn: Connection,
    path: PathBuf,
}

#[derive(Clone, Debug)]
pub struct BackupEntry {
    pub id: String,
    pub date: Option<String>,
    pub bytes: u64,
    pub current: bool,
}

#[derive(Clone, Debug)]
pub struct Account {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub opening_balance_cents: i64,
    pub external_id: Option<String>,
    pub credit_limit_cents: Option<i64>,
    pub closed: bool,
    pub category_id: Option<String>,
    pub crypto_amount: Option<String>,
}

#[derive(Clone, Debug)]
pub struct Category {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub budget_category_id: Option<String>,
    pub hidden: bool,
    pub carry_over: bool,
}

#[derive(Clone, Debug)]
pub struct Payee {
    pub id: String,
    pub name: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct MonthAmount {
    pub period: String,
    pub amount_cents: i64,
}

#[derive(Clone, Debug, Serialize)]
pub struct Split {
    pub category_id: String,
    pub amount_cents: i64,
}

#[derive(Clone, Debug, Serialize)]
pub struct Transaction {
    pub id: String,
    pub account_id: String,
    pub posted_on: String,
    pub payee: String,
    pub amount_cents: i64,
    pub kind: String,
    pub category_id: Option<String>,
    pub counterparty_account_id: Option<String>,
    pub note: String,
    pub external_id: Option<String>,
    pub splits: Vec<Split>,
}

#[derive(Clone, Debug)]
pub struct BudgetLine {
    pub category_id: String,
    pub name: String,
    pub kind: String,
    pub planned_cents: i64,
    pub actual_cents: i64,
}

#[derive(Clone, Debug)]
pub struct Recurring {
    pub id: String,
    pub payee: String,
    pub account_id: String,
    pub category_id: Option<String>,
    pub amount_cents: i64,
    pub kind: String,
    pub cadence: String,
    pub day_of_month: Option<i64>,
    pub next_on: String,
    pub active: bool,
    pub counterparty_account_id: Option<String>,
}

#[derive(Clone, Debug)]
pub struct DetectedRecurring {
    pub payee: String,
    pub months: i64,
    pub total_cents: i64,
}

#[derive(Clone, Debug)]
pub struct Settings {
    pub currency: String,
    pub week_starts_on: String,
    pub use_week: bool,
    pub use_day: bool,
    pub financial_goal: Option<String>,
    pub budget_type: Option<String>,
    pub last_backup_on: Option<String>,
}

#[derive(Clone, Debug, Default)]
pub struct SettingsUpdate {
    pub currency: Option<String>,
    pub week_starts_on: Option<String>,
    pub use_week: Option<bool>,
    pub use_day: Option<bool>,
    pub financial_goal: Option<String>,
    pub budget_type: Option<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct AllocationRule {
    pub id: String,
    pub category_id: String,
    pub name: String,
    pub role: String,
    pub percent_bps: Option<i64>,
    pub amount_cents: Option<i64>,
    pub account_ids: Vec<String>,
}

#[derive(Clone, Debug)]
pub struct NewAllocation {
    pub category_id: String,
    pub role: String,
    pub percent_bps: Option<i64>,
    pub amount_cents: Option<i64>,
    pub account_ids: Vec<String>,
}

#[derive(Clone, Debug)]
pub struct CategoryUpdate {
    pub name: Option<String>,
    pub budget_category_id: Option<Option<String>>,
    pub hidden: Option<bool>,
    pub carry_over: Option<bool>,
}

#[derive(Clone, Debug, Serialize)]
pub struct Summary {
    pub period: String,
    pub currency: String,
    pub budget_type: Option<String>,
    pub income_cents: i64,
    pub outflows_cents: i64,
    pub money_in_cents: i64,
    pub money_out_cents: i64,
    pub difference_cents: i64,
    pub assets_cents: i64,
    pub liabilities_cents: i64,
    pub net_cents: i64,
    pub rules: Vec<SummaryRule>,
    pub envelopes: Vec<EnvelopeLine>,
    pub days: Vec<DayGroup>,
    pub weeks: Vec<WeekGroup>,
    pub uncategorized: Vec<Transaction>,
    pub assignment: Option<AssignmentCheck>,
}

#[derive(Clone, Debug, Serialize)]
pub struct SummaryRule {
    pub category_id: String,
    pub name: String,
    pub role: String,
    pub planned_cents: i64,
    pub actual_cents: i64,
    pub checked: bool,
    pub met: bool,
    pub difference_cents: i64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub assigned_cents: Option<i64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub unallocated_cents: Option<i64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub carryover_cents: Option<i64>,
}

#[derive(Clone, Debug, Serialize)]
pub struct EnvelopeLine {
    pub category_id: String,
    pub name: String,
    pub last_month_cents: i64,
    pub this_month_cents: i64,
    pub total_cents: i64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub budget_category_id: Option<String>,
    pub actual_cents: i64,
}

#[derive(Clone, Debug, Serialize)]
pub struct DayGroup {
    pub category_id: String,
    pub name: String,
    pub days: Vec<DayPoint>,
}

#[derive(Clone, Debug, Serialize)]
pub struct DayPoint {
    pub date: String,
    pub planned_cents: i64,
}

#[derive(Clone, Debug, Serialize)]
pub struct WeekGroup {
    pub category_id: String,
    pub name: String,
    pub weeks: Vec<WeekPoint>,
}

#[derive(Clone, Debug, Serialize)]
pub struct WeekPoint {
    pub start: String,
    pub end: String,
    pub planned_cents: i64,
}

#[derive(Clone, Debug, Serialize)]
pub struct AssignmentCheck {
    pub assigned_cents: i64,
    pub income_cents: i64,
    pub met: bool,
    pub difference_cents: i64,
}

#[derive(Clone, Debug)]
pub struct ConnectionRow {
    pub id: String,
    pub provider: String,
    pub label: String,
    pub secret: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct ChatMessage {
    pub id: String,
    pub thread_id: String,
    pub role: String,
    pub body: String,
    pub created_at: String,
}

#[derive(Clone, Debug)]
pub struct NewAccount {
    pub name: String,
    pub kind: String,
    pub opening_balance_cents: i64,
    pub external_id: Option<String>,
    pub credit_limit_cents: Option<i64>,
    pub category_id: Option<String>,
    pub crypto_amount: Option<String>,
}

#[derive(Clone, Debug)]
pub struct NewCategory {
    pub name: String,
    pub kind: String,
}

#[derive(Clone, Debug)]
pub struct NewTransaction {
    pub account_id: String,
    pub posted_on: String,
    pub payee: String,
    pub amount_cents: i64,
    pub kind: String,
    pub category_id: Option<String>,
    pub counterparty_account_id: Option<String>,
    pub note: String,
    pub external_id: Option<String>,
    pub require_category: bool,
    pub splits: Vec<NewSplit>,
}

#[derive(Clone, Debug)]
pub struct NewSplit {
    pub category_id: String,
    pub amount_cents: i64,
}

#[derive(Clone, Debug)]
pub struct NewRecurring {
    pub payee: String,
    pub account_id: String,
    pub category_id: Option<String>,
    pub amount_cents: i64,
    pub kind: String,
    pub cadence: String,
    pub day_of_month: Option<i64>,
    pub next_on: String,
    pub counterparty_account_id: Option<String>,
}

#[derive(Clone, Debug)]
pub struct ImportRow {
    pub account_id: String,
    pub posted_on: String,
    pub payee: String,
    pub amount_cents: i64,
    pub kind: TxKind,
    pub category_id: Option<String>,
    pub counterparty_account_id: Option<String>,
    pub external_id: String,
}

struct ImportMatch {
    kind: TxKind,
    category_id: Option<String>,
    counterparty_account_id: Option<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct PayeeRule {
    pub id: String,
    pub match_text: String,
    pub kind: String,
    pub category_id: Option<String>,
    pub category_name: Option<String>,
    pub counterparty_account_id: Option<String>,
    pub dest_account_name: Option<String>,
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct ImportReport {
    pub added: u32,
    pub skipped: u32,
    pub errors: Vec<String>,
}

fn now_stamp() -> String {
    time::OffsetDateTime::now_utc()
        .unix_timestamp()
        .to_string()
}

fn id() -> String {
    Uuid::new_v4().to_string()
}

impl Db {
    pub fn open(path: &std::path::Path) -> Result<Self, DbError> {
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent).map_err(|err| DbError::Message(err.to_string()))?;
            }
        }
        let conn = Connection::open(path)?;
        conn.pragma_update(None, "foreign_keys", "ON")?;
        conn.pragma_update(None, "journal_mode", "WAL")?;
        Ok(Self {
            conn,
            path: path.to_path_buf(),
        })
    }

    pub fn migrate(&self) -> Result<(), DbError> {
        let version: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |row| row.get(0))?;
        if version < 1 {
            self.conn.execute_batch(
                "
                CREATE TABLE settings (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    currency TEXT NOT NULL
                );
                INSERT INTO settings (id, currency) VALUES (1, 'USD');

                CREATE TABLE accounts (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    kind TEXT NOT NULL CHECK (kind IN ('checking','savings','cash','credit','loan')),
                    opening_balance_cents INTEGER NOT NULL,
                    external_id TEXT,
                    created_at TEXT NOT NULL
                );
                CREATE UNIQUE INDEX accounts_external_id
                    ON accounts(external_id) WHERE external_id IS NOT NULL;

                CREATE TABLE categories (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    kind TEXT NOT NULL CHECK (kind IN ('income','expense')),
                    created_at TEXT NOT NULL
                );

                CREATE TABLE budget_lines (
                    category_id TEXT NOT NULL REFERENCES categories(id),
                    period TEXT NOT NULL,
                    planned_cents INTEGER NOT NULL,
                    PRIMARY KEY (category_id, period)
                );

                CREATE TABLE transactions (
                    id TEXT PRIMARY KEY,
                    account_id TEXT NOT NULL REFERENCES accounts(id),
                    posted_on TEXT NOT NULL,
                    payee TEXT NOT NULL,
                    amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
                    kind TEXT NOT NULL CHECK (kind IN ('income','expense','transfer','debt_payment')),
                    category_id TEXT REFERENCES categories(id),
                    counterparty_account_id TEXT REFERENCES accounts(id),
                    note TEXT NOT NULL DEFAULT '',
                    external_id TEXT,
                    created_at TEXT NOT NULL
                );
                CREATE INDEX transactions_posted_on ON transactions(posted_on);
                CREATE INDEX transactions_account ON transactions(account_id);
                CREATE UNIQUE INDEX transactions_external_id
                    ON transactions(external_id) WHERE external_id IS NOT NULL;

                CREATE TABLE recurring_rules (
                    id TEXT PRIMARY KEY,
                    payee TEXT NOT NULL,
                    account_id TEXT NOT NULL REFERENCES accounts(id),
                    category_id TEXT REFERENCES categories(id),
                    amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
                    kind TEXT NOT NULL,
                    cadence TEXT NOT NULL CHECK (cadence IN ('weekly','monthly')),
                    day_of_month INTEGER,
                    next_on TEXT NOT NULL,
                    active INTEGER NOT NULL DEFAULT 1
                );

                CREATE TABLE connections (
                    id TEXT PRIMARY KEY,
                    provider TEXT NOT NULL CHECK (provider IN ('simplefin','gocardless')),
                    label TEXT NOT NULL,
                    secret TEXT NOT NULL,
                    created_at TEXT NOT NULL
                );

                CREATE TABLE chat_messages (
                    id TEXT PRIMARY KEY,
                    thread_id TEXT NOT NULL,
                    role TEXT NOT NULL,
                    body TEXT NOT NULL,
                    created_at TEXT NOT NULL
                );
                CREATE INDEX chat_thread ON chat_messages(thread_id, created_at);

                PRAGMA user_version = 1;
                ",
            )?;
        }
        let version: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |row| row.get(0))?;
        if version < 2 {
            self.migrate_v2()?;
        }
        let version: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |row| row.get(0))?;
        if version < 3 {
            self.migrate_v3()?;
        }
        let version: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |row| row.get(0))?;
        if version < 4 {
            self.migrate_v4()?;
        }
        let version: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |row| row.get(0))?;
        if version < 5 {
            self.migrate_v5()?;
        }
        let version: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |row| row.get(0))?;
        if version < 6 {
            self.migrate_v6()?;
        }
        let version: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |row| row.get(0))?;
        if version < 7 {
            self.migrate_v7()?;
        }
        let version: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |row| row.get(0))?;
        if version < 8 {
            self.migrate_v8()?;
        }
        let version: i64 = self
            .conn
            .query_row("PRAGMA user_version", [], |row| row.get(0))?;
        if version < 9 {
            self.migrate_v9()?;
        }
        Ok(())
    }

    fn migrate_v2(&self) -> Result<(), DbError> {
        self.conn.pragma_update(None, "foreign_keys", "OFF")?;
        self.conn.execute_batch(
            "
            ALTER TABLE settings ADD COLUMN week_starts_on TEXT NOT NULL DEFAULT 'mon';
            ALTER TABLE settings ADD COLUMN use_week INTEGER NOT NULL DEFAULT 0;
            ALTER TABLE settings ADD COLUMN use_day INTEGER NOT NULL DEFAULT 0;
            ALTER TABLE settings ADD COLUMN financial_goal TEXT;
            ALTER TABLE settings ADD COLUMN budget_type TEXT;
            ALTER TABLE settings ADD COLUMN last_backup_on TEXT;

            ALTER TABLE accounts ADD COLUMN closed INTEGER NOT NULL DEFAULT 0;
            ALTER TABLE accounts ADD COLUMN connection_id TEXT;
            ALTER TABLE accounts ADD COLUMN bank_balance_cents INTEGER;
            ALTER TABLE accounts ADD COLUMN last_synced_at TEXT;

            ALTER TABLE categories ADD COLUMN budget_category_id TEXT;
            ALTER TABLE categories ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0;
            ALTER TABLE categories ADD COLUMN carry_over INTEGER NOT NULL DEFAULT 0;

            ALTER TABLE connections ADD COLUMN sync_from TEXT;

            CREATE TABLE payees (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL
            );
            CREATE UNIQUE INDEX payees_name ON payees(name COLLATE NOCASE);
            CREATE UNIQUE INDEX IF NOT EXISTS accounts_name ON accounts(name COLLATE NOCASE);
            CREATE UNIQUE INDEX IF NOT EXISTS categories_name ON categories(name COLLATE NOCASE);

            CREATE TABLE allocation_rules (
                id TEXT PRIMARY KEY,
                category_id TEXT NOT NULL REFERENCES categories(id),
                role TEXT NOT NULL CHECK (role IN ('spending','savings','debt_paydown')),
                percent_bps INTEGER,
                amount_cents INTEGER
            );
            CREATE TABLE allocation_accounts (
                allocation_rule_id TEXT NOT NULL REFERENCES allocation_rules(id) ON DELETE CASCADE,
                account_id TEXT NOT NULL REFERENCES accounts(id),
                PRIMARY KEY (allocation_rule_id, account_id)
            );
            CREATE UNIQUE INDEX allocation_accounts_account ON allocation_accounts(account_id);

            CREATE TABLE import_matches (
                id TEXT PRIMARY KEY,
                match_text TEXT NOT NULL,
                payee_id TEXT NOT NULL REFERENCES payees(id),
                category_id TEXT REFERENCES categories(id)
            );
            ",
        )?;

        let mut names = Vec::new();
        {
            let mut stmt = self.conn.prepare("SELECT payee FROM transactions")?;
            let rows = stmt.query_map([], |row| row.get::<_, String>(0))?;
            for row in rows {
                names.push(row?);
            }
        }
        {
            let mut stmt = self.conn.prepare("SELECT payee FROM recurring_rules")?;
            let rows = stmt.query_map([], |row| row.get::<_, String>(0))?;
            for row in rows {
                names.push(row?);
            }
        }
        let mut payee_ids: HashMap<String, String> = HashMap::new();
        for name in names {
            let trimmed = name.trim();
            if trimmed.is_empty() {
                continue;
            }
            let key = trimmed.to_lowercase();
            if payee_ids.contains_key(&key) {
                continue;
            }
            let payee_id = id();
            self.conn.execute(
                "INSERT INTO payees (id, name) VALUES (?1, ?2)",
                params![payee_id, trimmed],
            )?;
            payee_ids.insert(key, payee_id);
        }

        self.conn.execute_batch(
            "
            CREATE TABLE transactions_v2 (
                id TEXT PRIMARY KEY,
                account_id TEXT NOT NULL REFERENCES accounts(id),
                posted_on TEXT NOT NULL,
                payee_id TEXT NOT NULL REFERENCES payees(id),
                amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
                kind TEXT NOT NULL CHECK (kind IN ('income','expense','transfer','debt_payment')),
                category_id TEXT REFERENCES categories(id),
                counterparty_account_id TEXT REFERENCES accounts(id),
                note TEXT NOT NULL DEFAULT '',
                imported_payee TEXT,
                external_id TEXT,
                cleared INTEGER NOT NULL DEFAULT 0,
                reconciled INTEGER NOT NULL DEFAULT 0 CHECK (reconciled = 0 OR cleared = 1),
                schedule_id TEXT,
                created_at TEXT NOT NULL
            );
            ",
        )?;
        let transaction_rows: Vec<(String, String, String, String, i64, String, Option<String>, Option<String>, String, Option<String>, String)> = {
            let mut stmt = self.conn.prepare(
                "SELECT id, account_id, posted_on, payee, amount_cents, kind, category_id,
                        counterparty_account_id, note, external_id, created_at
                 FROM transactions",
            )?;
            let rows = stmt.query_map([], |row| {
                Ok((
                    row.get(0)?,
                    row.get(1)?,
                    row.get(2)?,
                    row.get(3)?,
                    row.get(4)?,
                    row.get(5)?,
                    row.get(6)?,
                    row.get(7)?,
                    row.get(8)?,
                    row.get(9)?,
                    row.get(10)?,
                ))
            })?;
            rows.collect::<Result<Vec<_>, _>>()?
        };
        for row in transaction_rows {
            let key = row.3.trim().to_lowercase();
            let payee_id = payee_ids.get(&key).ok_or_else(|| {
                DbError::Message(format!("payee {} could not be moved", row.3))
            })?;
            self.conn.execute(
                "INSERT INTO transactions_v2 (
                    id, account_id, posted_on, payee_id, amount_cents, kind, category_id,
                    counterparty_account_id, note, external_id, created_at
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
                params![row.0, row.1, row.2, payee_id, row.4, row.5, row.6, row.7, row.8, row.9, row.10],
            )?;
        }

        self.conn.execute_batch(
            "
            CREATE TABLE recurring_v2 (
                id TEXT PRIMARY KEY,
                payee_id TEXT NOT NULL REFERENCES payees(id),
                account_id TEXT NOT NULL REFERENCES accounts(id),
                counterparty_account_id TEXT REFERENCES accounts(id),
                category_id TEXT REFERENCES categories(id),
                amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
                kind TEXT NOT NULL CHECK (kind IN ('income','expense','transfer','debt_payment')),
                cadence TEXT NOT NULL CHECK (cadence IN ('weekly','monthly')),
                day_of_month INTEGER,
                next_on TEXT NOT NULL,
                active INTEGER NOT NULL DEFAULT 1
            );
            ",
        )?;
        let recurring_rows: Vec<(String, String, String, Option<String>, i64, String, String, Option<i64>, String, i64)> = {
            let mut stmt = self.conn.prepare(
                "SELECT id, payee, account_id, category_id, amount_cents, kind, cadence, day_of_month, next_on, active
                 FROM recurring_rules",
            )?;
            let rows = stmt.query_map([], |row| {
                Ok((
                    row.get(0)?,
                    row.get(1)?,
                    row.get(2)?,
                    row.get(3)?,
                    row.get(4)?,
                    row.get(5)?,
                    row.get(6)?,
                    row.get(7)?,
                    row.get(8)?,
                    row.get(9)?,
                ))
            })?;
            rows.collect::<Result<Vec<_>, _>>()?
        };
        for row in recurring_rows {
            let key = row.1.trim().to_lowercase();
            let payee_id = payee_ids.get(&key).ok_or_else(|| {
                DbError::Message(format!("payee {} could not be moved", row.1))
            })?;
            self.conn.execute(
                "INSERT INTO recurring_v2 (
                    id, payee_id, account_id, category_id, amount_cents, kind, cadence, day_of_month, next_on, active
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                params![row.0, payee_id, row.2, row.3, row.4, row.5, row.6, row.7, row.8, row.9],
            )?;
        }

        self.conn.execute_batch(
            "
            DROP TABLE transactions;
            ALTER TABLE transactions_v2 RENAME TO transactions;
            CREATE INDEX transactions_posted_on ON transactions(posted_on);
            CREATE INDEX transactions_account ON transactions(account_id);
            CREATE UNIQUE INDEX transactions_external_id
                ON transactions(external_id) WHERE external_id IS NOT NULL;

            DROP TABLE recurring_rules;
            ALTER TABLE recurring_v2 RENAME TO recurring_rules;

            CREATE TABLE transaction_splits (
                id TEXT PRIMARY KEY,
                transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
                position INTEGER NOT NULL,
                category_id TEXT NOT NULL REFERENCES categories(id),
                amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
                UNIQUE (transaction_id, position)
            );

            PRAGMA user_version = 2;
            ",
        )?;
        self.conn.pragma_update(None, "foreign_keys", "ON")?;
        Ok(())
    }

    fn migrate_v3(&self) -> Result<(), DbError> {
        self.conn.execute_batch(
            "
            ALTER TABLE accounts ADD COLUMN credit_limit_cents INTEGER;
            PRAGMA user_version = 3;
            ",
        )?;
        Ok(())
    }

    fn migrate_v4(&self) -> Result<(), DbError> {
        let has_column: i64 = self.conn.query_row(
            "SELECT COUNT(*) FROM pragma_table_info('recurring_rules') WHERE name = 'counterparty_account_id'",
            [],
            |row| row.get(0),
        )?;
        if has_column == 0 {
            self.conn.execute(
                "ALTER TABLE recurring_rules ADD COLUMN counterparty_account_id TEXT REFERENCES accounts(id)",
                [],
            )?;
        }
        self.conn.pragma_update(None, "user_version", 4)?;
        Ok(())
    }

    fn migrate_v5(&self) -> Result<(), DbError> {
        self.conn.pragma_update(None, "foreign_keys", "OFF")?;
        self.conn.execute_batch(
            "
            CREATE TABLE recurring_v5 (
                id TEXT PRIMARY KEY,
                payee_id TEXT NOT NULL REFERENCES payees(id),
                account_id TEXT NOT NULL REFERENCES accounts(id),
                counterparty_account_id TEXT REFERENCES accounts(id),
                category_id TEXT REFERENCES categories(id),
                amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
                kind TEXT NOT NULL CHECK (kind IN ('income','expense','transfer','debt_payment')),
                cadence TEXT NOT NULL CHECK (cadence IN ('daily','weekly','monthly')),
                day_of_month INTEGER,
                next_on TEXT NOT NULL,
                active INTEGER NOT NULL DEFAULT 1
            );
            INSERT INTO recurring_v5 (
                id, payee_id, account_id, counterparty_account_id, category_id,
                amount_cents, kind, cadence, day_of_month, next_on, active
            )
            SELECT id, payee_id, account_id, counterparty_account_id, category_id,
                   amount_cents, kind, cadence, day_of_month, next_on, active
            FROM recurring_rules;
            DROP TABLE recurring_rules;
            ALTER TABLE recurring_v5 RENAME TO recurring_rules;
            PRAGMA user_version = 5;
            ",
        )?;
        self.conn.pragma_update(None, "foreign_keys", "ON")?;
        Ok(())
    }

    fn migrate_v6(&self) -> Result<(), DbError> {
        let has_kind: i64 = self.conn.query_row(
            "SELECT COUNT(*) FROM pragma_table_info('import_matches') WHERE name = 'kind'",
            [],
            |row| row.get(0),
        )?;
        if has_kind == 0 {
            self.conn.execute(
                "ALTER TABLE import_matches ADD COLUMN kind TEXT NOT NULL DEFAULT 'expense'",
                [],
            )?;
        }
        let has_dest: i64 = self.conn.query_row(
            "SELECT COUNT(*) FROM pragma_table_info('import_matches') WHERE name = 'counterparty_account_id'",
            [],
            |row| row.get(0),
        )?;
        if has_dest == 0 {
            self.conn.execute(
                "ALTER TABLE import_matches ADD COLUMN counterparty_account_id TEXT REFERENCES accounts(id)",
                [],
            )?;
        }
        self.conn.execute_batch(
            "
            DELETE FROM import_matches
            WHERE id NOT IN (
                SELECT MIN(id) FROM import_matches GROUP BY match_text COLLATE NOCASE
            );
            CREATE UNIQUE INDEX IF NOT EXISTS import_matches_text ON import_matches(match_text COLLATE NOCASE);
            PRAGMA user_version = 6;
            ",
        )?;
        Ok(())
    }

    fn migrate_v7(&self) -> Result<(), DbError> {
        self.conn.pragma_update(None, "foreign_keys", "OFF")?;
        self.conn.execute_batch(
            "
            CREATE TABLE transactions_v7 (
                id TEXT PRIMARY KEY,
                account_id TEXT NOT NULL REFERENCES accounts(id),
                posted_on TEXT NOT NULL,
                payee_id TEXT NOT NULL REFERENCES payees(id),
                amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
                kind TEXT NOT NULL CHECK (kind IN ('income','expense','transfer','debt_payment','ignore')),
                category_id TEXT REFERENCES categories(id),
                counterparty_account_id TEXT REFERENCES accounts(id),
                note TEXT NOT NULL DEFAULT '',
                imported_payee TEXT,
                external_id TEXT,
                cleared INTEGER NOT NULL DEFAULT 0,
                reconciled INTEGER NOT NULL DEFAULT 0 CHECK (reconciled = 0 OR cleared = 1),
                schedule_id TEXT,
                created_at TEXT NOT NULL
            );
            INSERT INTO transactions_v7 (
                id, account_id, posted_on, payee_id, amount_cents, kind, category_id,
                counterparty_account_id, note, imported_payee, external_id, cleared, reconciled,
                schedule_id, created_at
            )
            SELECT id, account_id, posted_on, payee_id, amount_cents, kind, category_id,
                   counterparty_account_id, note, imported_payee, external_id, cleared, reconciled,
                   schedule_id, created_at
            FROM transactions;
            DROP TABLE transactions;
            ALTER TABLE transactions_v7 RENAME TO transactions;
            CREATE INDEX transactions_posted_on ON transactions(posted_on);
            CREATE INDEX transactions_account ON transactions(account_id);
            CREATE UNIQUE INDEX transactions_external_id
                ON transactions(external_id) WHERE external_id IS NOT NULL;

            CREATE TABLE recurring_v7 (
                id TEXT PRIMARY KEY,
                payee_id TEXT NOT NULL REFERENCES payees(id),
                account_id TEXT NOT NULL REFERENCES accounts(id),
                counterparty_account_id TEXT REFERENCES accounts(id),
                category_id TEXT REFERENCES categories(id),
                amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
                kind TEXT NOT NULL CHECK (kind IN ('income','expense','transfer','debt_payment','ignore')),
                cadence TEXT NOT NULL CHECK (cadence IN ('daily','weekly','monthly')),
                day_of_month INTEGER,
                next_on TEXT NOT NULL,
                active INTEGER NOT NULL DEFAULT 1
            );
            INSERT INTO recurring_v7 (
                id, payee_id, account_id, counterparty_account_id, category_id,
                amount_cents, kind, cadence, day_of_month, next_on, active
            )
            SELECT id, payee_id, account_id, counterparty_account_id, category_id,
                   amount_cents, kind, cadence, day_of_month, next_on, active
            FROM recurring_rules;
            DROP TABLE recurring_rules;
            ALTER TABLE recurring_v7 RENAME TO recurring_rules;
            PRAGMA user_version = 7;
            ",
        )?;
        self.conn.pragma_update(None, "foreign_keys", "ON")?;
        Ok(())
    }

    fn migrate_v8(&self) -> Result<(), DbError> {
        self.conn.execute_batch(
            "
            ALTER TABLE accounts ADD COLUMN category_id TEXT REFERENCES categories(id);
            PRAGMA user_version = 8;
            ",
        )?;
        Ok(())
    }

    fn migrate_v9(&self) -> Result<(), DbError> {
        self.conn.pragma_update(None, "foreign_keys", "OFF")?;
        self.conn.execute_batch(
            "
            CREATE TABLE accounts_v9 (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                kind TEXT NOT NULL CHECK (kind IN ('checking','savings','cash','credit','loan','crypto')),
                opening_balance_cents INTEGER NOT NULL,
                external_id TEXT,
                created_at TEXT NOT NULL,
                closed INTEGER NOT NULL DEFAULT 0,
                connection_id TEXT,
                bank_balance_cents INTEGER,
                last_synced_at TEXT,
                credit_limit_cents INTEGER,
                category_id TEXT REFERENCES categories(id),
                crypto_amount TEXT
            );
            INSERT INTO accounts_v9 (
                id, name, kind, opening_balance_cents, external_id, created_at, closed,
                connection_id, bank_balance_cents, last_synced_at, credit_limit_cents, category_id,
                crypto_amount
            )
            SELECT id, name, kind, opening_balance_cents, external_id, created_at, closed,
                   connection_id, bank_balance_cents, last_synced_at, credit_limit_cents, category_id,
                   NULL
            FROM accounts;
            DROP TABLE accounts;
            ALTER TABLE accounts_v9 RENAME TO accounts;
            CREATE UNIQUE INDEX accounts_external_id
                ON accounts(external_id) WHERE external_id IS NOT NULL;
            PRAGMA user_version = 9;
            ",
        )?;
        self.conn.pragma_update(None, "foreign_keys", "ON")?;
        Ok(())
    }

    pub fn settings(&self) -> Result<Settings, DbError> {
        self.conn
            .query_row(
                "SELECT currency, week_starts_on, use_week, use_day, financial_goal, budget_type, last_backup_on
                 FROM settings WHERE id = 1",
                [],
                |row| {
                    let goal: Option<String> = row.get(4)?;
                    Ok(Settings {
                        currency: row.get(0)?,
                        week_starts_on: row.get(1)?,
                        use_week: row.get::<_, i64>(2)? == 1,
                        use_day: row.get::<_, i64>(3)? == 1,
                        financial_goal: goal.filter(|value| !value.trim().is_empty()),
                        budget_type: row.get(5)?,
                        last_backup_on: row.get(6)?,
                    })
                },
            )
            .map_err(DbError::from)
    }

    pub fn update_settings(&self, update: &SettingsUpdate) -> Result<Settings, DbError> {
        let current = self.settings()?;
        let currency = match &update.currency {
            Some(value) => parse_currency(value)?,
            None => current.currency,
        };
        let week_starts_on = match &update.week_starts_on {
            Some(value) => Weekday::parse(value)?.as_str().to_string(),
            None => current.week_starts_on,
        };
        let use_week = update.use_week.unwrap_or(current.use_week);
        let use_day = update.use_day.unwrap_or(current.use_day);
        let financial_goal = match &update.financial_goal {
            Some(value) if value.trim().is_empty() => None,
            Some(value) => Some(value.trim().to_string()),
            None => current.financial_goal,
        };
        let budget_type = match &update.budget_type {
            Some(value) => Some(parse_budget_type(value)?),
            None => current.budget_type,
        };
        self.conn.execute(
            "UPDATE settings
             SET currency = ?1, week_starts_on = ?2, use_week = ?3, use_day = ?4,
                 financial_goal = ?5, budget_type = ?6
             WHERE id = 1",
            params![
                currency,
                week_starts_on,
                if use_week { 1 } else { 0 },
                if use_day { 1 } else { 0 },
                financial_goal,
                budget_type
            ],
        )?;
        if update.budget_type.is_some() {
            self.apply_budget_type_defaults()?;
        }
        self.settings()
    }

    pub fn maybe_daily_backup(&self) -> Result<bool, DbError> {
        let today = today_iso();
        if self.settings()?.last_backup_on.as_deref() == Some(today.as_str()) {
            return Ok(false);
        }
        self.backup_now()?;
        Ok(true)
    }

    pub fn backup_now(&self) -> Result<BackupEntry, DbError> {
        let today = today_iso();
        let dest = self.dated_backup_path(&today)?;
        self.snapshot_to(&dest)?;
        self.set_last_backup_on(&today)?;
        self.entry_for(&dest, Some(today), true)
    }

    pub fn list_backups(&self) -> Result<Vec<BackupEntry>, DbError> {
        let today = today_iso();
        let dir = self.backups_dir()?;
        let mut dated = Vec::new();
        let mut before = None;
        if dir.is_dir() {
            for entry in std::fs::read_dir(&dir).map_err(|err| DbError::Message(err.to_string()))? {
                let entry = entry.map_err(|err| DbError::Message(err.to_string()))?;
                let path = entry.path();
                let name = entry.file_name().to_string_lossy().into_owned();
                if name == "budget-before-restore.db" {
                    before = Some(self.entry_for(&path, None, false)?);
                    continue;
                }
                let Some(date) = name
                    .strip_prefix("budget-")
                    .and_then(|value| value.strip_suffix(".db"))
                    .filter(|value| is_backup_date(value))
                else {
                    continue;
                };
                dated.push(self.entry_for(&path, Some(date.to_string()), date == today)?);
            }
        }
        dated.sort_by(|a, b| b.id.cmp(&a.id));
        let mut out = Vec::new();
        if let Some(before) = before {
            out.push(before);
        }
        out.extend(dated);
        Ok(out)
    }

    pub fn restore(&mut self, id: &str) -> Result<(), DbError> {
        let source = self.backup_file(id)?;
        if !source.exists() {
            return Err(DbError::Message(format!("backup {id} not found")));
        }
        let today = today_iso();
        let today_path = self.dated_backup_path(&today)?;
        if !today_path.exists() {
            self.snapshot_to(&today_path)?;
            self.set_last_backup_on(&today)?;
        }
        if id != BEFORE_RESTORE_ID {
            let before = self.backups_dir()?.join("budget-before-restore.db");
            self.snapshot_to(&before)?;
        }
        self.replace_live_with(&source)
    }

    fn backups_dir(&self) -> Result<PathBuf, DbError> {
        let parent = self
            .path
            .parent()
            .filter(|path| !path.as_os_str().is_empty())
            .map(Path::to_path_buf)
            .unwrap_or_else(|| PathBuf::from("."));
        Ok(parent.join("backups"))
    }

    fn dated_backup_path(&self, date: &str) -> Result<PathBuf, DbError> {
        Ok(self.backups_dir()?.join(format!("budget-{date}.db")))
    }

    fn backup_file(&self, id: &str) -> Result<PathBuf, DbError> {
        if id == BEFORE_RESTORE_ID {
            return Ok(self.backups_dir()?.join("budget-before-restore.db"));
        }
        if !is_backup_date(id) {
            return Err(DbError::Message("unknown backup".into()));
        }
        self.dated_backup_path(id)
    }

    fn snapshot_to(&self, dest: &Path) -> Result<(), DbError> {
        if let Some(parent) = dest.parent() {
            std::fs::create_dir_all(parent).map_err(|err| DbError::Message(err.to_string()))?;
        }
        if dest.exists() {
            std::fs::remove_file(dest).map_err(|err| DbError::Message(err.to_string()))?;
        }
        let _ = self.conn.execute_batch("PRAGMA wal_checkpoint(PASSIVE);");
        let sql = format!("VACUUM INTO '{}'", sqlite_path(dest));
        self.conn.execute(&sql, [])?;
        Ok(())
    }

    fn set_last_backup_on(&self, date: &str) -> Result<(), DbError> {
        self.conn.execute(
            "UPDATE settings SET last_backup_on = ?1 WHERE id = 1",
            params![date],
        )?;
        Ok(())
    }

    fn entry_for(&self, path: &Path, date: Option<String>, current: bool) -> Result<BackupEntry, DbError> {
        let bytes = std::fs::metadata(path)
            .map(|meta| meta.len())
            .unwrap_or(0);
        Ok(BackupEntry {
            id: date.clone().unwrap_or_else(|| BEFORE_RESTORE_ID.to_string()),
            date,
            bytes,
            current,
        })
    }

    fn replace_live_with(&mut self, source: &Path) -> Result<(), DbError> {
        let _ = self.conn.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);");
        let live = self.path.clone();
        self.conn = Connection::open_in_memory()?;
        remove_sidecars(&live);
        std::fs::copy(source, &live).map_err(|err| DbError::Message(err.to_string()))?;
        remove_sidecars(&live);
        let conn = Connection::open(&live)?;
        conn.pragma_update(None, "foreign_keys", "ON")?;
        conn.pragma_update(None, "journal_mode", "WAL")?;
        self.conn = conn;
        self.migrate()?;
        Ok(())
    }

    pub fn list_accounts(&self) -> Result<Vec<Account>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT id, name, kind, opening_balance_cents, external_id, credit_limit_cents, closed, category_id, crypto_amount
             FROM accounts ORDER BY name COLLATE NOCASE",
        )?;
        let rows = stmt.query_map([], map_account)?;
        rows.collect::<Result<Vec<_>, _>>().map_err(DbError::from)
    }

    pub fn create_account(&self, new: NewAccount) -> Result<Account, DbError> {
        let name = require_name(&new.name)?;
        let kind = AccountKind::parse(&new.kind)?;
        if kind.is_debt() && new.opening_balance_cents < 0 {
            return Err(DbError::Message(
                "a debt account's opening balance is the amount owed and cannot be negative".into(),
            ));
        }
        let credit_limit_cents = validate_credit_limit(kind, new.credit_limit_cents)?;
        let category_id = self.resolve_loan_category(kind, Some(new.category_id), None)?;
        let crypto_amount = resolve_crypto_amount(kind, Some(new.crypto_amount), None)?;
        let account = Account {
            id: id(),
            name,
            kind: kind.as_str().to_string(),
            opening_balance_cents: new.opening_balance_cents,
            external_id: new.external_id,
            credit_limit_cents,
            closed: false,
            category_id,
            crypto_amount,
        };
        self.conn.execute(
            "INSERT INTO accounts (id, name, kind, opening_balance_cents, external_id, credit_limit_cents, created_at, category_id, crypto_amount)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
            params![
                account.id,
                account.name,
                account.kind,
                account.opening_balance_cents,
                account.external_id,
                account.credit_limit_cents,
                now_stamp(),
                account.category_id,
                account.crypto_amount
            ],
        )?;
        Ok(account)
    }

    pub fn update_account(
        &self,
        account_id: &str,
        name: Option<String>,
        opening_balance_cents: Option<i64>,
        credit_limit_cents: Option<Option<i64>>,
        closed: Option<bool>,
        kind: Option<String>,
        category_id: Option<Option<String>>,
        crypto_amount: Option<Option<String>>,
    ) -> Result<Account, DbError> {
        let current = self.account(account_id)?;
        let name = match name {
            Some(value) => require_name(&value)?,
            None => current.name,
        };
        let opening = opening_balance_cents.unwrap_or(current.opening_balance_cents);
        let kind = match kind {
            Some(value) => AccountKind::parse(&value)?,
            None => AccountKind::parse(&current.kind)?,
        };
        if kind.as_str() != current.kind {
            self.assert_kind_fits_account(account_id, kind)?;
        }
        let credit_limit = if !matches!(kind, AccountKind::Credit) {
            None
        } else {
            match credit_limit_cents {
                Some(value) => validate_credit_limit(kind, value)?,
                None => current.credit_limit_cents,
            }
        };
        let closed = closed.unwrap_or(current.closed);
        let category_id = self.resolve_loan_category(kind, category_id, current.category_id)?;
        let crypto_amount = resolve_crypto_amount(kind, crypto_amount, current.crypto_amount)?;
        self.conn.execute(
            "UPDATE accounts SET name = ?1, kind = ?2, opening_balance_cents = ?3, credit_limit_cents = ?4, closed = ?5, category_id = ?6, crypto_amount = ?7 WHERE id = ?8",
            params![name, kind.as_str(), opening, credit_limit, if closed { 1 } else { 0 }, category_id, crypto_amount, account_id],
        )?;
        self.account(account_id)
    }

    fn assert_kind_fits_account(&self, account_id: &str, new_kind: AccountKind) -> Result<(), DbError> {
        for tx in self.list_transactions(None, None)? {
            let is_source = tx.account_id == account_id;
            let is_dest = tx.counterparty_account_id.as_deref() == Some(account_id);
            if !is_source && !is_dest {
                continue;
            }
            let source = self.account(&tx.account_id)?;
            let dest = match &tx.counterparty_account_id {
                Some(id) => Some(self.account(id)?),
                None => None,
            };
            let source_kind = if is_source {
                new_kind
            } else {
                AccountKind::parse(&source.kind)?
            };
            let dest_kind = dest
                .as_ref()
                .map(|item| {
                    if is_dest {
                        Ok(new_kind)
                    } else {
                        AccountKind::parse(&item.kind)
                    }
                })
                .transpose()?;
            let category = match &tx.category_id {
                Some(id) => Some(self.category(id)?),
                None => None,
            };
            validate_transaction(&TxDraft {
                kind: TxKind::parse(&tx.kind)?,
                amount_cents: tx.amount_cents,
                source_kind,
                dest_kind,
                category_kind: category
                    .as_ref()
                    .map(|item| CategoryKind::parse(&item.kind))
                    .transpose()?,
                require_category: false,
            })?;
        }
        Ok(())
    }

    fn transfer_category_id(
        &self,
        dest: Option<&Account>,
        requested: Option<String>,
    ) -> Result<Option<String>, DbError> {
        let Some(dest) = dest else {
            return Ok(None);
        };
        if !AccountKind::parse(&dest.kind)?.is_savings_like() {
            return Ok(None);
        }
        let Some(category_id) = requested else {
            return Ok(None);
        };
        if self.is_savings_goal_category(&category_id)? {
            Ok(Some(category_id))
        } else {
            Ok(None)
        }
    }

    fn is_savings_goal_category(&self, category_id: &str) -> Result<bool, DbError> {
        let category = self.category(category_id)?;
        if category.kind != "expense" {
            return Ok(false);
        }
        let Some(parent_id) = category.budget_category_id else {
            return Ok(false);
        };
        let role: Option<String> = self
            .conn
            .query_row(
                "SELECT role FROM allocation_rules WHERE category_id = ?1",
                [parent_id],
                |row| row.get(0),
            )
            .optional()?;
        Ok(role.as_deref() == Some("savings"))
    }

    fn resolve_loan_category(
        &self,
        kind: AccountKind,
        requested: Option<Option<String>>,
        current: Option<String>,
    ) -> Result<Option<String>, DbError> {
        if kind != AccountKind::Loan {
            if matches!(requested, Some(Some(_))) {
                return Err(DbError::Message(
                    "only a loan can count toward a category".into(),
                ));
            }
            return Ok(None);
        }
        let value = match requested {
            Some(value) => value,
            None => current,
        };
        let Some(category_id) = value else {
            return Ok(None);
        };
        self.assert_spending_leaf(&category_id)?;
        Ok(Some(category_id))
    }

    fn assert_spending_leaf(&self, category_id: &str) -> Result<(), DbError> {
        let category = self.category(category_id)?;
        if category.kind != "expense" {
            return Err(DbError::Message(
                "a loan can only count toward an expense category".into(),
            ));
        }
        let as_rule: i64 = self.conn.query_row(
            "SELECT COUNT(*) FROM allocation_rules WHERE category_id = ?1",
            [category_id],
            |row| row.get(0),
        )?;
        if as_rule > 0 {
            return Err(DbError::Message(
                "pick a Needs or Wants subcategory".into(),
            ));
        }
        if let Some(parent_id) = &category.budget_category_id {
            let role: Option<String> = self
                .conn
                .query_row(
                    "SELECT role FROM allocation_rules WHERE category_id = ?1",
                    [parent_id],
                    |row| row.get(0),
                )
                .optional()?;
            if role.as_deref() == Some("savings") {
                return Err(DbError::Message(
                    "a loan cannot count toward Savings".into(),
                ));
            }
        }
        Ok(())
    }

    fn resolved_transaction_dest(
        &self,
        kind: TxKind,
        source_id: &str,
        dest: Option<&Account>,
        _category_id: Option<&str>,
        _dest_allowed: bool,
    ) -> Result<Option<String>, DbError> {
        match kind {
            TxKind::Transfer | TxKind::DebtPayment => {
                let dest = dest.ok_or_else(|| {
                    DbError::Message("a transfer needs a destination account".into())
                })?;
                if dest.id == source_id {
                    return Err(DbError::Message(
                        "the source and destination must be different accounts".into(),
                    ));
                }
                Ok(Some(dest.id.clone()))
            }
            TxKind::Expense => Ok(None),
            _ => Ok(None),
        }
    }

    pub fn delete_account(&self, account_id: &str) -> Result<Option<Account>, DbError> {
        let _ = self.account(account_id)?;
        if self.account_in_use(account_id)? {
            return Ok(Some(self.update_account(account_id, None, None, None, Some(true), None, None, None)?));
        }
        self.conn.execute(
            "UPDATE import_matches SET counterparty_account_id = NULL WHERE counterparty_account_id = ?1",
            [account_id],
        )?;
        self.conn
            .execute("DELETE FROM accounts WHERE id = ?1", [account_id])?;
        Ok(None)
    }

    fn account_in_use(&self, account_id: &str) -> Result<bool, DbError> {
        let transactions: i64 = self.conn.query_row(
            "SELECT COUNT(*) FROM transactions
             WHERE account_id = ?1 OR counterparty_account_id = ?1",
            [account_id],
            |row| row.get(0),
        )?;
        let recurring: i64 = self.conn.query_row(
            "SELECT COUNT(*) FROM recurring_rules WHERE account_id = ?1",
            [account_id],
            |row| row.get(0),
        )?;
        let marked: i64 = self.conn.query_row(
            "SELECT COUNT(*) FROM allocation_accounts WHERE account_id = ?1",
            [account_id],
            |row| row.get(0),
        )?;
        Ok(transactions > 0 || recurring > 0 || marked > 0)
    }

    pub fn account(&self, account_id: &str) -> Result<Account, DbError> {
        self.conn
            .query_row(
                "SELECT id, name, kind, opening_balance_cents, external_id, credit_limit_cents, closed, category_id, crypto_amount FROM accounts WHERE id = ?1",
                [account_id],
                map_account,
            )
            .optional()?
            .ok_or_else(|| DbError::Message("account not found".into()))
    }

    pub fn account_by_external(&self, external_id: &str) -> Result<Option<Account>, DbError> {
        Ok(self
            .conn
            .query_row(
                "SELECT id, name, kind, opening_balance_cents, external_id, credit_limit_cents, closed, category_id, crypto_amount FROM accounts WHERE external_id = ?1",
                [external_id],
                map_account,
            )
            .optional()?)
    }

    pub fn account_by_name(&self, name: &str) -> Result<Option<Account>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT id, name, kind, opening_balance_cents, external_id, credit_limit_cents, closed, category_id, crypto_amount
             FROM accounts WHERE name = ?1 COLLATE NOCASE",
        )?;
        let rows = stmt
            .query_map([name], map_account)?
            .collect::<Result<Vec<_>, _>>()?;
        if rows.len() > 1 {
            return Err(DbError::Message(format!(
                "more than one account is named {name}"
            )));
        }
        Ok(rows.into_iter().next())
    }

    pub fn list_categories(&self) -> Result<Vec<Category>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT id, name, kind, budget_category_id, hidden, carry_over
             FROM categories ORDER BY kind, name COLLATE NOCASE",
        )?;
        let rows = stmt.query_map([], map_category)?;
        rows.collect::<Result<Vec<_>, _>>().map_err(DbError::from)
    }

    pub fn create_category(&self, new: NewCategory) -> Result<Category, DbError> {
        let name = require_name(&new.name)?;
        if self.category_by_name(&name)?.is_some() {
            return Err(DbError::Message(format!(
                "a category named {name} already exists"
            )));
        }
        let kind = CategoryKind::parse(&new.kind)?;
        let carry_over = kind == CategoryKind::Expense
            && uses_envelope_carry(self.settings()?.budget_type.as_deref());
        let category = Category {
            id: id(),
            name,
            kind: kind.as_str().to_string(),
            budget_category_id: None,
            hidden: false,
            carry_over,
        };
        self.conn.execute(
            "INSERT INTO categories (id, name, kind, hidden, carry_over, created_at)
             VALUES (?1, ?2, ?3, 0, ?4, ?5)",
            params![
                category.id,
                category.name,
                category.kind,
                if carry_over { 1 } else { 0 },
                now_stamp()
            ],
        )?;
        Ok(category)
    }

    pub fn update_category(&self, category_id: &str, update: &CategoryUpdate) -> Result<Category, DbError> {
        let current = self.category(category_id)?;
        let name = match &update.name {
            Some(value) => require_name(value)?,
            None => current.name,
        };
        let budget_category_id = match &update.budget_category_id {
            Some(value) => value.clone(),
            None => current.budget_category_id,
        };
        self.validate_budget_category(category_id, budget_category_id.as_deref())?;
        let hidden = update.hidden.unwrap_or(current.hidden);
        let carry_over = update.carry_over.unwrap_or(current.carry_over);
        self.conn.execute(
            "UPDATE categories
             SET name = ?1, budget_category_id = ?2, hidden = ?3, carry_over = ?4
             WHERE id = ?5",
            params![
                name,
                budget_category_id,
                if hidden { 1 } else { 0 },
                if carry_over { 1 } else { 0 },
                category_id
            ],
        )?;
        self.category(category_id)
    }

    pub fn delete_category(&self, category_id: &str) -> Result<(), DbError> {
        let _ = self.category(category_id)?;
        let splits: i64 = self.conn.query_row(
            "SELECT COUNT(*) FROM transaction_splits WHERE category_id = ?1",
            [category_id],
            |row| row.get(0),
        )?;
        if splits > 0 {
            return Err(DbError::Message(
                "this category is used on a split".into(),
            ));
        }
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "UPDATE categories SET budget_category_id = NULL WHERE budget_category_id = ?1",
            [category_id],
        )?;
        tx.execute(
            "UPDATE transactions SET category_id = NULL WHERE category_id = ?1",
            [category_id],
        )?;
        tx.execute(
            "UPDATE recurring_rules SET category_id = NULL WHERE category_id = ?1",
            [category_id],
        )?;
        tx.execute(
            "UPDATE import_matches SET category_id = NULL WHERE category_id = ?1",
            [category_id],
        )?;
        tx.execute(
            "UPDATE accounts SET category_id = NULL WHERE category_id = ?1",
            [category_id],
        )?;
        tx.execute(
            "DELETE FROM budget_lines WHERE category_id = ?1",
            [category_id],
        )?;
        tx.execute(
            "DELETE FROM allocation_rules WHERE category_id = ?1",
            [category_id],
        )?;
        tx.execute("DELETE FROM categories WHERE id = ?1", [category_id])?;
        tx.commit()?;
        Ok(())
    }

    fn validate_budget_category(&self, category_id: &str, parent_id: Option<&str>) -> Result<(), DbError> {
        let Some(parent_id) = parent_id else {
            return Ok(());
        };
        if parent_id == category_id {
            return Err(DbError::Message(
                "a category cannot point at itself".into(),
            ));
        }
        let parent = self.category(parent_id)?;
        if parent.budget_category_id.is_some() {
            return Err(DbError::Message(
                "a budget category cannot point at another budget category".into(),
            ));
        }
        if is_hybrid_envelope(self.settings()?.budget_type.as_deref()) {
            let rules: i64 = self.conn.query_row(
                "SELECT COUNT(*) FROM allocation_rules WHERE category_id = ?1",
                [parent_id],
                |row| row.get(0),
            )?;
            if rules == 0 {
                return Err(DbError::Message(
                    "a nested category has to point at a 50/30/20 budget category".into(),
                ));
            }
        }
        let children: i64 = self.conn.query_row(
            "SELECT COUNT(*) FROM categories WHERE budget_category_id = ?1",
            [category_id],
            |row| row.get(0),
        )?;
        if children > 0 {
            return Err(DbError::Message(
                "a category that other categories point at cannot point at a budget category".into(),
            ));
        }
        Ok(())
    }

    pub fn category(&self, category_id: &str) -> Result<Category, DbError> {
        self.conn
            .query_row(
                "SELECT id, name, kind, budget_category_id, hidden, carry_over
                 FROM categories WHERE id = ?1",
                [category_id],
                map_category,
            )
            .optional()?
            .ok_or_else(|| DbError::Message("category not found".into()))
    }

    pub fn category_by_name(&self, name: &str) -> Result<Option<Category>, DbError> {
        Ok(self
            .conn
            .query_row(
                "SELECT id, name, kind, budget_category_id, hidden, carry_over
                 FROM categories WHERE name = ?1 COLLATE NOCASE",
                [name],
                map_category,
            )
            .optional()?)
    }

    pub fn budget(&self, period: &str) -> Result<Vec<BudgetLine>, DbError> {
        let (start, end) = period_bounds(period)?;
        let categories = self.list_categories()?;
        let mut lines = Vec::with_capacity(categories.len());
        for category in categories {
            let planned = self.planned_cents(&category.id, period)?;
            let actual = self.category_actual(&category.id, &category.kind, &start, &end)?;
            lines.push(BudgetLine {
                category_id: category.id,
                name: category.name,
                kind: category.kind,
                planned_cents: planned,
                actual_cents: actual,
            });
        }
        Ok(lines)
    }

    pub fn set_budget(&self, period: &str, lines: &[(String, i64)]) -> Result<(), DbError> {
        parse_period(period)?;
        self.enforce_assignment_cap(period, lines)?;
        let tx = self.conn.unchecked_transaction()?;
        for (category_id, planned) in lines {
            if *planned < 0 {
                return Err(DbError::Message("a planned amount cannot be negative".into()));
            }
            let exists: Option<String> = tx
                .query_row(
                    "SELECT id FROM categories WHERE id = ?1",
                    [category_id],
                    |row| row.get(0),
                )
                .optional()?;
            if exists.is_none() {
                return Err(DbError::Message("category not found".into()));
            }
            tx.execute(
                "INSERT INTO budget_lines (category_id, period, planned_cents) VALUES (?1, ?2, ?3)
                 ON CONFLICT(category_id, period) DO UPDATE SET planned_cents = excluded.planned_cents",
                params![category_id, period, planned],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    pub fn list_transactions(
        &self,
        period: Option<&str>,
        account_id: Option<&str>,
    ) -> Result<Vec<Transaction>, DbError> {
        let (start, end) = match period {
            Some(period) => {
                let bounds = period_bounds(period)?;
                (Some(bounds.0), Some(bounds.1))
            }
            None => (None, None),
        };
        let mut stmt = self.conn.prepare(
            "SELECT t.id, t.account_id, t.posted_on, p.name, t.amount_cents, t.kind, t.category_id,
                    t.counterparty_account_id, t.note, t.external_id
             FROM transactions t
             JOIN payees p ON p.id = t.payee_id
             WHERE (?1 IS NULL OR t.account_id = ?1 OR t.counterparty_account_id = ?1)
               AND (?2 IS NULL OR (t.posted_on >= ?2 AND t.posted_on < ?3))
             ORDER BY t.posted_on DESC, t.created_at DESC",
        )?;
        let mut rows = stmt
            .query_map(params![account_id, start, end], map_transaction)?
            .collect::<Result<Vec<_>, _>>()?;
        self.attach_splits(&mut rows)?;
        Ok(rows)
    }

    pub fn effects(&self) -> Result<Vec<TxEffect>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT account_id, counterparty_account_id, kind, amount_cents FROM transactions",
        )?;
        let rows = stmt.query_map([], |row| {
            Ok(TxEffect {
                account_id: row.get(0)?,
                counterparty_account_id: row.get(1)?,
                kind: TxKind::parse(&row.get::<_, String>(2)?).unwrap_or(TxKind::Expense),
                amount_cents: row.get(3)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(DbError::from)
    }

    pub fn balances(&self) -> Result<Vec<(Account, i64)>, DbError> {
        let accounts = self.list_accounts()?;
        let effects = self.effects()?;
        let mut out = Vec::with_capacity(accounts.len());
        for account in accounts {
            let kind = AccountKind::parse(&account.kind)?;
            let balance = account_balance(
                account.opening_balance_cents,
                &account.id,
                kind,
                &effects,
            );
            out.push((account, balance));
        }
        Ok(out)
    }

    pub fn create_transaction(&self, new: NewTransaction) -> Result<Transaction, DbError> {
        let transaction = self.insert_transaction(&new, None)?;
        self.remember_payee_rule(&transaction, None)?;
        Ok(transaction)
    }

    fn insert_transaction(
        &self,
        new: &NewTransaction,
        existing_id: Option<String>,
    ) -> Result<Transaction, DbError> {
        let payee = require_name(&new.payee)?;
        parse_iso_date(&new.posted_on)?;
        let kind = TxKind::parse(&new.kind)?;
        let source = self.account(&new.account_id)?;
        let dest = match kind {
            TxKind::Expense => None,
            _ => match &new.counterparty_account_id {
                Some(account_id) => Some(self.account(account_id)?),
                None => None,
            },
        };
        if dest.as_ref().map(|item| &item.id) == Some(&source.id) {
            return Err(DbError::Message(
                "the source and destination must be different accounts".into(),
            ));
        }
        if source.closed || dest.as_ref().is_some_and(|item| item.closed) {
            return Err(DbError::Message("a closed account cannot take new transactions".into()));
        }
        let category = match &new.category_id {
            Some(category_id) => Some(self.category(category_id)?),
            None => None,
        };
        validate_transaction(&TxDraft {
            kind,
            amount_cents: new.amount_cents,
            source_kind: AccountKind::parse(&source.kind)?,
            dest_kind: dest
                .as_ref()
                .map(|item| AccountKind::parse(&item.kind))
                .transpose()?,
            category_kind: category
                .as_ref()
                .map(|item| CategoryKind::parse(&item.kind))
                .transpose()?,
            require_category: new.require_category,
        })?;
        let mut category_id = match kind {
            TxKind::Expense => category.map(|item| item.id),
            TxKind::Transfer => self.transfer_category_id(dest.as_ref(), new.category_id.clone())?,
            _ => None,
        };
        let splits = self.validated_splits(kind, new.amount_cents, &new.splits)?;
        if !splits.is_empty() {
            if category_id.is_some() {
                return Err(DbError::Message(
                    "a split transaction has no category of its own".into(),
                ));
            }
            category_id = None;
        }
        let dest_id = self.resolved_transaction_dest(
            kind,
            &source.id,
            dest.as_ref(),
            category_id.as_deref(),
            splits.is_empty(),
        )?;
        let payee_id = self.ensure_payee(&payee)?;
        let transaction_id = existing_id.unwrap_or_else(id);
        self.conn.execute(
            "INSERT INTO transactions (
                id, account_id, posted_on, payee_id, amount_cents, kind, category_id,
                counterparty_account_id, note, external_id, created_at
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
            params![
                transaction_id,
                source.id,
                new.posted_on,
                payee_id,
                new.amount_cents,
                kind.as_str(),
                category_id,
                dest_id,
                new.note,
                new.external_id,
                now_stamp()
            ],
        )?;
        self.write_splits(&transaction_id, &splits)?;
        self.transaction(&transaction_id)
    }

    pub fn update_transaction(
        &self,
        transaction_id: &str,
        payee: Option<String>,
        posted_on: Option<String>,
        note: Option<String>,
        category_id: Option<Option<String>>,
        kind: Option<String>,
        counterparty_account_id: Option<Option<String>>,
        match_rule: Option<String>,
    ) -> Result<Transaction, DbError> {
        let current = self.transaction(transaction_id)?;
        let payee = match payee {
            Some(value) => require_name(&value)?,
            None => current.payee,
        };
        let posted_on = posted_on.unwrap_or(current.posted_on);
        parse_iso_date(&posted_on)?;
        let note = note.unwrap_or(current.note);
        let kind = match kind {
            Some(value) => TxKind::parse(&value)?,
            None => TxKind::parse(&current.kind)?,
        };
        if !current.splits.is_empty() && !matches!(kind, TxKind::Expense) {
            return Err(DbError::Message(
                "a split transaction can only stay an expense".into(),
            ));
        }
        let source = self.account(&current.account_id)?;
        let requested_dest = match counterparty_account_id {
            Some(value) => value,
            None => current.counterparty_account_id.clone(),
        };
        let dest = match kind {
            TxKind::Expense => None,
            _ => match &requested_dest {
                Some(account_id) => Some(self.account(account_id)?),
                None => None,
            },
        };
        let requested_category = match category_id {
            Some(value) => value,
            None => current.category_id.clone(),
        };
        let category_id = match kind {
            TxKind::Expense if current.splits.is_empty() => requested_category,
            TxKind::Transfer => self.transfer_category_id(dest.as_ref(), requested_category)?,
            _ => None,
        };
        let category = match &category_id {
            Some(value) => Some(self.category(value)?),
            None => None,
        };
        validate_transaction(&TxDraft {
            kind,
            amount_cents: current.amount_cents,
            source_kind: AccountKind::parse(&source.kind)?,
            dest_kind: dest
                .as_ref()
                .map(|item| AccountKind::parse(&item.kind))
                .transpose()?,
            category_kind: category
                .as_ref()
                .map(|item| CategoryKind::parse(&item.kind))
                .transpose()?,
            require_category: false,
        })?;
        let dest_id = self.resolved_transaction_dest(
            kind,
            &source.id,
            dest.as_ref(),
            category_id.as_deref(),
            current.splits.is_empty(),
        )?;
        let payee_id = self.ensure_payee(&payee)?;
        self.conn.execute(
            "UPDATE transactions
             SET payee_id = ?1, posted_on = ?2, note = ?3, category_id = ?4, kind = ?5,
                 counterparty_account_id = ?6
             WHERE id = ?7",
            params![
                payee_id,
                posted_on,
                note,
                category_id,
                kind.as_str(),
                dest_id,
                transaction_id
            ],
        )?;
        let transaction = self.transaction(transaction_id)?;
        self.remember_payee_rule(&transaction, match_rule.as_deref())?;
        Ok(transaction)
    }

    pub fn delete_transaction(&self, transaction_id: &str) -> Result<(), DbError> {
        let changed = self
            .conn
            .execute("DELETE FROM transactions WHERE id = ?1", [transaction_id])?;
        if changed == 0 {
            return Err(DbError::Message("transaction not found".into()));
        }
        Ok(())
    }

    pub fn transaction(&self, transaction_id: &str) -> Result<Transaction, DbError> {
        let mut transaction = self
            .conn
            .query_row(
                "SELECT t.id, t.account_id, t.posted_on, p.name, t.amount_cents, t.kind, t.category_id,
                        t.counterparty_account_id, t.note, t.external_id
                 FROM transactions t
                 JOIN payees p ON p.id = t.payee_id
                 WHERE t.id = ?1",
                [transaction_id],
                map_transaction,
            )
            .optional()?
            .ok_or_else(|| DbError::Message("transaction not found".into()))?;
        self.attach_splits(std::slice::from_mut(&mut transaction))?;
        Ok(transaction)
    }

    fn transaction_by_external(&self, external_id: &str) -> Result<Option<Transaction>, DbError> {
        let mut transaction = self
            .conn
            .query_row(
                "SELECT t.id, t.account_id, t.posted_on, p.name, t.amount_cents, t.kind, t.category_id,
                        t.counterparty_account_id, t.note, t.external_id
                 FROM transactions t
                 JOIN payees p ON p.id = t.payee_id
                 WHERE t.external_id = ?1",
                [external_id],
                map_transaction,
            )
            .optional()?;
        if let Some(item) = transaction.as_mut() {
            self.attach_splits(std::slice::from_mut(item))?;
        }
        Ok(transaction)
    }

    fn apply_rule_to_existing_import(&self, external_id: &str, row: &ImportRow) -> Result<(), DbError> {
        let Some(current) = self.transaction_by_external(external_id)? else {
            return Ok(());
        };
        if current.kind != "expense" || current.category_id.is_some() || !current.splits.is_empty() {
            return Ok(());
        }
        if self.lookup_import_match(&row.payee)?.is_none() {
            return Ok(());
        }
        let (kind, category_id, dest) = self.apply_payee_rule(row);
        if kind.as_str() == current.kind
            && category_id == current.category_id
            && dest == current.counterparty_account_id
        {
            return Ok(());
        }
        self.update_transaction(
            &current.id,
            None,
            None,
            None,
            Some(category_id),
            Some(kind.as_str().to_string()),
            Some(dest),
            None,
        )?;
        Ok(())
    }

    pub fn apply_import(&self, rows: &[ImportRow]) -> Result<ImportReport, DbError> {
        let mut report = ImportReport::default();
        for row in rows {
            if row.external_id.is_empty() {
                report.skipped += 1;
                push_error(&mut report, "a row is missing an external id");
                continue;
            }
            let exists: Option<i64> = self
                .conn
                .query_row(
                    "SELECT 1 FROM transactions WHERE external_id = ?1",
                    [&row.external_id],
                    |row| row.get(0),
                )
                .optional()?;
            if exists.is_some() {
                self.apply_rule_to_existing_import(&row.external_id, row)?;
                report.skipped += 1;
                continue;
            }
            let (kind, category_id, counterparty_account_id) = self.apply_payee_rule(row);
            let new = NewTransaction {
                account_id: row.account_id.clone(),
                posted_on: row.posted_on.clone(),
                payee: row.payee.clone(),
                amount_cents: row.amount_cents,
                kind: kind.as_str().to_string(),
                category_id,
                counterparty_account_id,
                note: String::new(),
                external_id: Some(row.external_id.clone()),
                require_category: false,
                splits: Vec::new(),
            };
            match self.insert_transaction(&new, None) {
                Ok(_) => report.added += 1,
                Err(err) => {
                    report.skipped += 1;
                    push_error(&mut report, &err.to_string());
                }
            }
        }
        Ok(report)
    }

    pub fn list_recurring(&self) -> Result<Vec<Recurring>, DbError> {
        self.list_recurring_rows()
    }

    fn list_recurring_rows(&self) -> Result<Vec<Recurring>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT r.id, p.name, r.account_id, r.category_id, r.amount_cents, r.kind, r.cadence,
                    r.day_of_month, r.next_on, r.active, r.counterparty_account_id
             FROM recurring_rules r
             JOIN payees p ON p.id = r.payee_id
             ORDER BY p.name COLLATE NOCASE",
        )?;
        let rows = stmt.query_map([], |row| {
            Ok(Recurring {
                id: row.get(0)?,
                payee: row.get(1)?,
                account_id: row.get(2)?,
                category_id: row.get(3)?,
                amount_cents: row.get(4)?,
                kind: row.get(5)?,
                cadence: row.get(6)?,
                day_of_month: row.get(7)?,
                next_on: row.get(8)?,
                active: row.get::<_, i64>(9)? == 1,
                counterparty_account_id: row.get(10)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(DbError::from)
    }

    pub fn create_recurring(&self, new: NewRecurring) -> Result<Recurring, DbError> {
        let payee = require_name(&new.payee)?;
        parse_iso_date(&new.next_on)?;
        let kind = TxKind::parse(&new.kind)?;
        let cadence = Cadence::parse(&new.cadence)?;
        if new.amount_cents <= 0 {
            return Err(DbError::Message("amount must be greater than zero".into()));
        }
        self.account(&new.account_id)?;
        let stored_category = match kind {
            TxKind::Expense => new.category_id.clone(),
            _ => None,
        };
        if let Some(category_id) = &stored_category {
            self.category(category_id)?;
        }
        let dest = match &new.counterparty_account_id {
            Some(account_id) => Some(self.account(account_id)?),
            None => None,
        };
        let counterparty_account_id = self.resolved_transaction_dest(
            kind,
            &new.account_id,
            dest.as_ref(),
            stored_category.as_deref(),
            true,
        )?;
        let day_of_month = match cadence {
            Cadence::Monthly => Some(
                new.day_of_month
                    .unwrap_or_else(|| new.next_on[8..10].parse().unwrap_or(1)),
            ),
            Cadence::Daily | Cadence::Weekly => None,
        };
        let payee_id = self.ensure_payee(&payee)?;
        let recurring = Recurring {
            id: id(),
            payee,
            account_id: new.account_id.clone(),
            category_id: stored_category,
            amount_cents: new.amount_cents,
            kind: kind.as_str().to_string(),
            cadence: cadence.as_str().to_string(),
            day_of_month,
            next_on: new.next_on.clone(),
            active: true,
            counterparty_account_id,
        };
        self.conn.execute(
            "INSERT INTO recurring_rules (
                id, payee_id, account_id, category_id, amount_cents, kind, cadence, day_of_month,
                next_on, active, counterparty_account_id
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, 1, ?10)",
            params![
                recurring.id,
                payee_id,
                recurring.account_id,
                recurring.category_id,
                recurring.amount_cents,
                recurring.kind,
                recurring.cadence,
                recurring.day_of_month,
                recurring.next_on,
                recurring.counterparty_account_id
            ],
        )?;
        Ok(recurring)
    }

    pub fn update_recurring(&self, recurring_id: &str, new: NewRecurring, apply_from: Option<String>) -> Result<Recurring, DbError> {
        let existing = self
            .list_recurring_rows()?
            .into_iter()
            .find(|item| item.id == recurring_id)
            .ok_or_else(|| DbError::Message("recurring rule not found".into()))?;
        let payee = require_name(&new.payee)?;
        parse_iso_date(&new.next_on)?;
        let kind = TxKind::parse(&new.kind)?;
        let cadence = Cadence::parse(&new.cadence)?;
        if new.amount_cents <= 0 {
            return Err(DbError::Message("amount must be greater than zero".into()));
        }
        self.account(&new.account_id)?;
        let stored_category = match kind {
            TxKind::Expense => new.category_id.clone(),
            _ => None,
        };
        if let Some(category_id) = &stored_category {
            self.category(category_id)?;
        }
        let dest = match &new.counterparty_account_id {
            Some(account_id) => Some(self.account(account_id)?),
            None => None,
        };
        let counterparty_account_id = self.resolved_transaction_dest(
            kind,
            &new.account_id,
            dest.as_ref(),
            stored_category.as_deref(),
            true,
        )?;
        let day_of_month = match cadence {
            Cadence::Monthly => Some(
                new.day_of_month
                    .unwrap_or_else(|| new.next_on[8..10].parse().unwrap_or(1)),
            ),
            Cadence::Daily | Cadence::Weekly => None,
        };
        let payee_id = self.ensure_payee(&payee)?;
        self.conn.execute(
            "UPDATE recurring_rules SET
                payee_id = ?1, account_id = ?2, category_id = ?3, amount_cents = ?4, kind = ?5,
                cadence = ?6, day_of_month = ?7, next_on = ?8, counterparty_account_id = ?9
             WHERE id = ?10",
            params![
                payee_id,
                new.account_id,
                stored_category,
                new.amount_cents,
                kind.as_str(),
                cadence.as_str(),
                day_of_month,
                new.next_on,
                counterparty_account_id,
                recurring_id
            ],
        )?;
        let updated = Recurring {
            id: existing.id,
            payee,
            account_id: new.account_id,
            category_id: stored_category,
            amount_cents: new.amount_cents,
            kind: kind.as_str().to_string(),
            cadence: cadence.as_str().to_string(),
            day_of_month,
            next_on: new.next_on,
            active: existing.active,
            counterparty_account_id,
        };
        if let Some(from) = apply_from {
            parse_iso_date(&from)?;
            if from.as_str() < today_iso().as_str() {
                self.rewrite_recurring_posts(&updated, &from)?;
            }
        }
        Ok(updated)
    }

    fn rewrite_recurring_posts(&self, rule: &Recurring, apply_from: &str) -> Result<i64, DbError> {
        let prefix = format!("recurring:{}:%", rule.id);
        let mut stmt = self.conn.prepare(
            "SELECT id FROM transactions
             WHERE external_id LIKE ?1 AND posted_on >= ?2",
        )?;
        let ids = stmt
            .query_map(params![prefix, apply_from], |row| row.get::<_, String>(0))?
            .collect::<Result<Vec<_>, _>>()?;
        let payee_id = self.ensure_payee(&rule.payee)?;
        let source = self.account(&rule.account_id)?;
        let dest = match &rule.counterparty_account_id {
            Some(account_id) => Some(self.account(account_id)?),
            None => None,
        };
        if dest.as_ref().map(|item| &item.id) == Some(&source.id) {
            return Err(DbError::Message(
                "the source and destination must be different accounts".into(),
            ));
        }
        let kind = TxKind::parse(&rule.kind)?;
        let category = match &rule.category_id {
            Some(category_id) if rule.kind == "expense" => Some(self.category(category_id)?),
            _ => None,
        };
        validate_transaction(&TxDraft {
            kind,
            amount_cents: rule.amount_cents,
            source_kind: AccountKind::parse(&source.kind)?,
            dest_kind: dest
                .as_ref()
                .map(|item| AccountKind::parse(&item.kind))
                .transpose()?,
            category_kind: category
                .as_ref()
                .map(|item| CategoryKind::parse(&item.kind))
                .transpose()?,
            require_category: false,
        })?;
        let category_id = category.map(|item| item.id);
        let dest_id = dest.map(|item| item.id);
        let mut changed = 0;
        for transaction_id in ids {
            self.conn.execute(
                "UPDATE transactions
                 SET account_id = ?1, payee_id = ?2, amount_cents = ?3, kind = ?4,
                     category_id = ?5, counterparty_account_id = ?6
                 WHERE id = ?7",
                params![
                    source.id,
                    payee_id,
                    rule.amount_cents,
                    rule.kind,
                    category_id,
                    dest_id,
                    transaction_id
                ],
            )?;
            changed += 1;
        }
        Ok(changed)
    }

    pub fn delete_recurring(&self, recurring_id: &str) -> Result<(), DbError> {
        let changed = self
            .conn
            .execute("DELETE FROM recurring_rules WHERE id = ?1", [recurring_id])?;
        if changed == 0 {
            return Err(DbError::Message("recurring rule not found".into()));
        }
        Ok(())
    }

    pub fn apply_due_recurring(&self) -> Result<i64, DbError> {
        self.apply_due_recurring_on(&today_iso())
    }

    pub fn apply_due_recurring_on(&self, today: &str) -> Result<i64, DbError> {
        parse_iso_date(today)?;
        let rules = self.list_recurring_rows()?;
        let mut posted = 0;
        for rule in rules {
            if !rule.active {
                continue;
            }
            let cadence = Cadence::parse(&rule.cadence)?;
            let mut next_on = rule.next_on.clone();
            let mut steps = 0;
            while next_on.as_str() <= today && steps < 520 {
                let external_id = format!("recurring:{}:{}", rule.id, next_on);
                if !self.has_external_id(&external_id)? {
                    match self.create_transaction(NewTransaction {
                        account_id: rule.account_id.clone(),
                        posted_on: next_on.clone(),
                        payee: rule.payee.clone(),
                        amount_cents: rule.amount_cents,
                        kind: rule.kind.clone(),
                        category_id: if rule.kind == "expense" {
                            rule.category_id.clone()
                        } else {
                            None
                        },
                        counterparty_account_id: rule.counterparty_account_id.clone(),
                        note: String::new(),
                        external_id: Some(external_id),
                        require_category: false,
                        splits: Vec::new(),
                    }) {
                        Ok(_) => posted += 1,
                        Err(_) => break,
                    }
                }
                next_on = advance_recurring_on(&next_on, cadence, rule.day_of_month)?;
                steps += 1;
            }
            if next_on != rule.next_on {
                self.conn.execute(
                    "UPDATE recurring_rules SET next_on = ?1 WHERE id = ?2",
                    params![next_on, rule.id],
                )?;
            }
        }
        Ok(posted)
    }

    fn has_external_id(&self, external_id: &str) -> Result<bool, DbError> {
        let found: Option<i64> = self.conn.query_row(
            "SELECT 1 FROM transactions WHERE external_id = ?1",
            params![external_id],
            |row| row.get(0),
        )
        .optional()?;
        Ok(found.is_some())
    }

    /// Idempotent November 2026 demo rows (`external_id` prefix `seed:2026-11:`).
    pub fn seed_november_2026(&self) -> Result<i64, DbError> {
        let checking = self.ensure_named_account("Checking", "checking", 250_000, None)?;
        let savings = self.ensure_named_account("Savings", "savings", 1_200_000, None)?;
        let _card = self.ensure_named_account("Visa", "credit", 0, Some(500_000))?;
        if self.settings()?.budget_type.is_none() {
            self.update_settings(&SettingsUpdate {
                budget_type: Some("fifty_thirty_twenty_envelope".into()),
                ..SettingsUpdate::default()
            })?;
        }
        let needs = self.ensure_expense_category("Needs")?;
        let wants = self.ensure_expense_category("Wants")?;
        let groceries = self.ensure_nested_expense("Groceries", &needs)?;
        let rent = self.ensure_nested_expense("Rent", &needs)?;
        let utilities = self.ensure_nested_expense("Utilities", &needs)?;
        let dining = self.ensure_nested_expense("Dining", &wants)?;
        let streaming = self.ensure_nested_expense("Streaming", &wants)?;
        if is_hybrid_envelope(self.settings()?.budget_type.as_deref()) {
            self.set_budget(
                "2026-11",
                &[
                    (groceries.clone(), 50_000),
                    (rent.clone(), 180_000),
                    (utilities.clone(), 15_000),
                    (dining.clone(), 15_000),
                    (streaming.clone(), 1_200),
                ],
            )?;
        }
        let posted = [
            ("paycheck-1", "2026-11-01", "Paycheck", 400_000, "income", None, None),
            ("paycheck-2", "2026-11-15", "Paycheck", 400_000, "income", None, None),
            ("rent", "2026-11-01", "Landlord", 180_000, "expense", Some(rent.as_str()), None),
            ("groceries-1", "2026-11-03", "Market", 12_450, "expense", Some(groceries.as_str()), None),
            ("groceries-2", "2026-11-10", "Market", 8_732, "expense", Some(groceries.as_str()), None),
            ("groceries-3", "2026-11-17", "Market", 15_680, "expense", Some(groceries.as_str()), None),
            ("groceries-4", "2026-11-24", "Market", 9_100, "expense", Some(groceries.as_str()), None),
            ("electric", "2026-11-08", "City Power", 14_200, "expense", Some(utilities.as_str()), None),
            ("dining-1", "2026-11-05", "Cafe", 6_240, "expense", Some(dining.as_str()), None),
            ("dining-2", "2026-11-14", "Noodle Shop", 3_890, "expense", Some(dining.as_str()), None),
            ("dining-3", "2026-11-22", "Pizza", 4_150, "expense", Some(dining.as_str()), None),
            ("spotify", "2026-11-12", "Spotify", 1_099, "expense", Some(streaming.as_str()), None),
            ("save-1", "2026-11-07", "Move to savings", 40_000, "transfer", None, Some(savings.id.as_str())),
            ("save-2", "2026-11-14", "Move to savings", 40_000, "transfer", None, Some(savings.id.as_str())),
            ("save-3", "2026-11-21", "Move to savings", 40_000, "transfer", None, Some(savings.id.as_str())),
            ("save-4", "2026-11-28", "Move to savings", 40_000, "transfer", None, Some(savings.id.as_str())),
        ];
        let mut created = 0;
        for (key, posted_on, payee, amount_cents, kind, category_id, dest) in posted {
            let external_id = format!("seed:2026-11:{key}");
            if self.has_external_id(&external_id)? {
                continue;
            }
            self.create_transaction(NewTransaction {
                account_id: checking.id.clone(),
                posted_on: posted_on.into(),
                payee: payee.into(),
                amount_cents,
                kind: kind.into(),
                category_id: category_id.map(str::to_string),
                counterparty_account_id: dest.map(str::to_string),
                note: String::new(),
                external_id: Some(external_id),
                require_category: false,
                splits: Vec::new(),
            })?;
            created += 1;
        }
        Ok(created)
    }

    fn ensure_named_account(
        &self,
        name: &str,
        kind: &str,
        opening_balance_cents: i64,
        credit_limit_cents: Option<i64>,
    ) -> Result<Account, DbError> {
        for account in self.list_accounts()? {
            if account.name.eq_ignore_ascii_case(name) {
                return Ok(account);
            }
        }
        self.create_account(NewAccount {
            name: name.into(),
            kind: kind.into(),
            opening_balance_cents,
            external_id: None,
            credit_limit_cents,
            category_id: None,
            crypto_amount: None,
        })
    }

    fn ensure_nested_expense(&self, name: &str, parent_id: &str) -> Result<String, DbError> {
        if let Some(existing) = self.category_by_name(name)? {
            if existing.budget_category_id.as_deref() != Some(parent_id) {
                self.update_category(
                    &existing.id,
                    &CategoryUpdate {
                        name: None,
                        budget_category_id: Some(Some(parent_id.to_string())),
                        hidden: None,
                        carry_over: Some(true),
                    },
                )?;
            }
            return Ok(existing.id);
        }
        let category = self.create_category(NewCategory {
            name: name.to_string(),
            kind: "expense".to_string(),
        })?;
        self.update_category(
            &category.id,
            &CategoryUpdate {
                name: None,
                budget_category_id: Some(Some(parent_id.to_string())),
                hidden: None,
                carry_over: Some(true),
            },
        )?;
        Ok(category.id)
    }

    pub fn set_recurring_active(&self, recurring_id: &str, active: bool) -> Result<Recurring, DbError> {
        let changed = self.conn.execute(
            "UPDATE recurring_rules SET active = ?1 WHERE id = ?2",
            params![if active { 1 } else { 0 }, recurring_id],
        )?;
        if changed == 0 {
            return Err(DbError::Message("recurring rule not found".into()));
        }
        self.list_recurring_rows()?
            .into_iter()
            .find(|item| item.id == recurring_id)
            .ok_or_else(|| DbError::Message("recurring rule not found".into()))
    }

    pub fn detected_recurring(&self) -> Result<Vec<DetectedRecurring>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT lower(p.name) AS payee,
                    COUNT(DISTINCT substr(t.posted_on, 1, 7)) AS months,
                    SUM(t.amount_cents) AS total_cents
             FROM transactions t
             JOIN payees p ON p.id = t.payee_id
             WHERE t.kind = 'expense'
             GROUP BY lower(p.name)
             HAVING months >= 2
             ORDER BY months DESC, total_cents DESC",
        )?;
        let rows = stmt.query_map([], |row| {
            Ok(DetectedRecurring {
                payee: row.get(0)?,
                months: row.get(1)?,
                total_cents: row.get(2)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(DbError::from)
    }

    pub fn list_connections(&self) -> Result<Vec<ConnectionRow>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT id, provider, label, secret FROM connections ORDER BY created_at",
        )?;
        let rows = stmt.query_map([], |row| {
            Ok(ConnectionRow {
                id: row.get(0)?,
                provider: row.get(1)?,
                label: row.get(2)?,
                secret: row.get(3)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(DbError::from)
    }

    pub fn create_connection(
        &self,
        provider: &str,
        label: &str,
        secret: &str,
    ) -> Result<ConnectionRow, DbError> {
        if provider != "simplefin" && provider != "gocardless" {
            return Err(DbError::Message("unknown provider".into()));
        }
        let label = require_name(label)?;
        if secret.trim().is_empty() {
            return Err(DbError::Message("connection details are empty".into()));
        }
        let row = ConnectionRow {
            id: id(),
            provider: provider.to_string(),
            label,
            secret: secret.to_string(),
        };
        self.conn.execute(
            "INSERT INTO connections (id, provider, label, secret, created_at) VALUES (?1, ?2, ?3, ?4, ?5)",
            params![row.id, row.provider, row.label, row.secret, now_stamp()],
        )?;
        Ok(row)
    }

    pub fn connection(&self, connection_id: &str) -> Result<ConnectionRow, DbError> {
        self.conn
            .query_row(
                "SELECT id, provider, label, secret FROM connections WHERE id = ?1",
                [connection_id],
                |row| {
                    Ok(ConnectionRow {
                        id: row.get(0)?,
                        provider: row.get(1)?,
                        label: row.get(2)?,
                        secret: row.get(3)?,
                    })
                },
            )
            .optional()?
            .ok_or_else(|| DbError::Message("connection not found".into()))
    }

    pub fn save_chat_message(
        &self,
        thread_id: &str,
        role: &str,
        body: &str,
    ) -> Result<ChatMessage, DbError> {
        let message = ChatMessage {
            id: id(),
            thread_id: thread_id.to_string(),
            role: role.to_string(),
            body: body.to_string(),
            created_at: now_stamp(),
        };
        self.conn.execute(
            "INSERT INTO chat_messages (id, thread_id, role, body, created_at) VALUES (?1, ?2, ?3, ?4, ?5)",
            params![
                message.id,
                message.thread_id,
                message.role,
                message.body,
                message.created_at
            ],
        )?;
        Ok(message)
    }

    pub fn list_chat(&self, thread_id: &str) -> Result<Vec<ChatMessage>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT id, thread_id, role, body, created_at
             FROM chat_messages WHERE thread_id = ?1 ORDER BY created_at, id",
        )?;
        let rows = stmt.query_map([thread_id], |row| {
            Ok(ChatMessage {
                id: row.get(0)?,
                thread_id: row.get(1)?,
                role: row.get(2)?,
                body: row.get(3)?,
                created_at: row.get(4)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(DbError::from)
    }

    pub fn list_payees(&self) -> Result<Vec<Payee>, DbError> {
        let mut stmt = self
            .conn
            .prepare("SELECT id, name FROM payees ORDER BY name COLLATE NOCASE")?;
        let rows = stmt.query_map([], |row| {
            Ok(Payee {
                id: row.get(0)?,
                name: row.get(1)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(DbError::from)
    }

    pub fn create_payee(&self, name: &str) -> Result<Payee, DbError> {
        let id = self.ensure_payee(name)?;
        self.payee(&id)
    }

    pub fn update_payee(&self, payee_id: &str, name: &str) -> Result<Payee, DbError> {
        let name = require_name(name)?;
        let changed = self.conn.execute(
            "UPDATE payees SET name = ?1 WHERE id = ?2",
            params![name, payee_id],
        )?;
        if changed == 0 {
            return Err(DbError::Message("payee not found".into()));
        }
        self.payee(payee_id)
    }

    pub fn list_allocations(&self) -> Result<Vec<AllocationRule>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT r.id, r.category_id, c.name, r.role, r.percent_bps, r.amount_cents
             FROM allocation_rules r
             JOIN categories c ON c.id = r.category_id
             ORDER BY r.rowid",
        )?;
        let mut rules = stmt
            .query_map([], |row| {
                Ok(AllocationRule {
                    id: row.get(0)?,
                    category_id: row.get(1)?,
                    name: row.get(2)?,
                    role: row.get(3)?,
                    percent_bps: row.get(4)?,
                    amount_cents: row.get(5)?,
                    account_ids: Vec::new(),
                })
            })?
            .collect::<Result<Vec<_>, _>>()?;
        for rule in &mut rules {
            let mut accounts = self.conn.prepare(
                "SELECT account_id FROM allocation_accounts WHERE allocation_rule_id = ?1 ORDER BY account_id",
            )?;
            rule.account_ids = accounts
                .query_map([&rule.id], |row| row.get(0))?
                .collect::<Result<Vec<_>, _>>()?;
        }
        Ok(rules)
    }

    pub fn replace_allocations(&self, rules: &[NewAllocation]) -> Result<Vec<AllocationRule>, DbError> {
        let settings = self.settings()?;
        let budget_type = settings.budget_type.ok_or_else(|| {
            DbError::Message("choose a budget type before saving its rules".into())
        })?;
        self.validate_allocations(&budget_type, rules)?;
        let tx = self.conn.unchecked_transaction()?;
        tx.execute("DELETE FROM allocation_rules", [])?;
        for rule in rules {
            let rule_id = id();
            tx.execute(
                "INSERT INTO allocation_rules (id, category_id, role, percent_bps, amount_cents)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                params![
                    rule_id,
                    rule.category_id,
                    rule.role,
                    rule.percent_bps,
                    rule.amount_cents
                ],
            )?;
            for account_id in &rule.account_ids {
                tx.execute(
                    "INSERT INTO allocation_accounts (allocation_rule_id, account_id) VALUES (?1, ?2)",
                    params![rule_id, account_id],
                )?;
            }
        }
        tx.commit()?;
        self.list_allocations()
    }

    pub fn summary(&self, period: &str) -> Result<Summary, DbError> {
        let (start, end) = period_bounds(period)?;
        let settings = self.settings()?;
        let income_cents = self.sum_kind("income", &start, &end)?;
        let outflows_cents = self.sum_kind("expense", &start, &end)?;
        let balances = self.balances()?;
        let worth = net_worth(
            &balances
                .iter()
                .map(|(account, balance)| {
                    (
                        AccountKind::parse(&account.kind).unwrap_or(AccountKind::Checking),
                        *balance,
                    )
                })
                .collect::<Vec<_>>(),
        );
        let rules = self.summary_rules(period, &start, &end, income_cents, &settings)?;
        let envelopes = if uses_envelope_carry(settings.budget_type.as_deref()) {
            self.envelope_lines(period)?
        } else {
            Vec::new()
        };
        let shares = self.summary_shares(period, &settings, &rules, &envelopes)?;
        let uncategorized = self.uncategorized()?;
        let assignment_income = if settings.budget_type.as_deref() == Some("envelope") {
            self.sum_kind_excluding_debt("income", &start, &end)?
        } else {
            income_cents
        };
        let assignment = self.assignment_check(&settings, assignment_income, period)?;
        Ok(Summary {
            period: period.to_string(),
            currency: settings.currency,
            budget_type: settings.budget_type,
            income_cents,
            outflows_cents,
            money_in_cents: income_cents,
            money_out_cents: outflows_cents,
            difference_cents: income_cents - outflows_cents,
            assets_cents: worth.assets_cents,
            liabilities_cents: worth.liabilities_cents,
            net_cents: worth.net_cents,
            rules,
            envelopes,
            days: if settings.use_day { shares.0 } else { Vec::new() },
            weeks: if settings.use_week { shares.1 } else { Vec::new() },
            uncategorized,
            assignment,
        })
    }

    fn apply_payee_rule(
        &self,
        row: &ImportRow,
    ) -> (TxKind, Option<String>, Option<String>) {
        let Ok(Some(rule)) = self.lookup_import_match(&row.payee) else {
            return (
                row.kind,
                row.category_id.clone(),
                row.counterparty_account_id.clone(),
            );
        };
        if rule.counterparty_account_id.as_deref() == Some(row.account_id.as_str()) {
            return (
                row.kind,
                row.category_id.clone(),
                row.counterparty_account_id.clone(),
            );
        }
        let category_id = match rule.kind {
            TxKind::Expense | TxKind::Transfer => rule.category_id.or_else(|| row.category_id.clone()),
            _ => None,
        };
        let counterparty_account_id = match rule.kind {
            TxKind::Transfer | TxKind::DebtPayment | TxKind::Expense => rule
                .counterparty_account_id
                .or_else(|| row.counterparty_account_id.clone()),
            _ => None,
        };
        (rule.kind, category_id, counterparty_account_id)
    }

    fn lookup_import_match(&self, payee: &str) -> Result<Option<ImportMatch>, DbError> {
        let haystack = payee.to_lowercase();
        let normalized = normalize_payee(payee);
        if haystack.trim().is_empty() && normalized.is_empty() {
            return Ok(None);
        }
        let mut stmt = self.conn.prepare(
            "SELECT match_text, kind, category_id, counterparty_account_id FROM import_matches",
        )?;
        let rows = stmt.query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, Option<String>>(2)?,
                row.get::<_, Option<String>>(3)?,
            ))
        })?;
        let mut best: Option<ImportMatch> = None;
        let mut best_len = 0usize;
        for row in rows {
            let (match_text, kind, category_id, counterparty_account_id) = row?;
            let needle = match_text.trim().to_lowercase();
            if needle.is_empty() {
                continue;
            }
            let hit = haystack.contains(&needle) || normalized.contains(&needle);
            if hit && needle.len() >= best_len {
                best_len = needle.len();
                best = Some(ImportMatch {
                    kind: TxKind::parse(&kind)?,
                    category_id,
                    counterparty_account_id,
                });
            }
        }
        Ok(best)
    }

    fn remember_payee_rule(&self, transaction: &Transaction, match_rule: Option<&str>) -> Result<(), DbError> {
        if !transaction.splits.is_empty() {
            return Ok(());
        }
        let key = match match_rule {
            Some(text) if !text.trim().is_empty() => text.trim().to_string(),
            _ => normalize_payee(&transaction.payee),
        };
        if key.is_empty() {
            return Ok(());
        }
        let kind = TxKind::parse(&transaction.kind)?;
        let payee_id = self.ensure_payee(&transaction.payee)?;
        let category_id = match kind {
            TxKind::Expense | TxKind::Transfer => transaction.category_id.clone(),
            _ => None,
        };
        let dest_id = match kind {
            TxKind::Transfer | TxKind::DebtPayment | TxKind::Expense => {
                transaction.counterparty_account_id.clone()
            }
            _ => None,
        };
        let existing: Option<String> = self
            .conn
            .query_row(
                "SELECT id FROM import_matches WHERE match_text = ?1 COLLATE NOCASE",
                [&key],
                |row| row.get(0),
            )
            .optional()?;
        if let Some(match_id) = existing {
            self.conn.execute(
                "UPDATE import_matches
                 SET payee_id = ?1, category_id = ?2, kind = ?3, counterparty_account_id = ?4
                 WHERE id = ?5",
                params![payee_id, category_id, kind.as_str(), dest_id, match_id],
            )?;
        } else {
            self.conn.execute(
                "INSERT INTO import_matches (
                    id, match_text, payee_id, category_id, kind, counterparty_account_id
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![id(), key, payee_id, category_id, kind.as_str(), dest_id],
            )?;
        }
        self.backfill_blank_payees(transaction, &key, kind, category_id, dest_id)
    }

    pub fn list_payee_rules(&self) -> Result<Vec<PayeeRule>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT m.id, m.match_text, m.kind, m.category_id, c.name,
                    m.counterparty_account_id, a.name
             FROM import_matches m
             LEFT JOIN categories c ON c.id = m.category_id
             LEFT JOIN accounts a ON a.id = m.counterparty_account_id
             ORDER BY m.match_text COLLATE NOCASE",
        )?;
        let rows = stmt.query_map([], |row| {
            Ok(PayeeRule {
                id: row.get(0)?,
                match_text: row.get(1)?,
                kind: row.get(2)?,
                category_id: row.get(3)?,
                category_name: row.get(4)?,
                counterparty_account_id: row.get(5)?,
                dest_account_name: row.get(6)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(DbError::from)
    }

    pub fn delete_payee_rule(&self, id: &str) -> Result<(), DbError> {
        let changed = self
            .conn
            .execute("DELETE FROM import_matches WHERE id = ?1", [id])?;
        if changed == 0 {
            return Err(DbError::Message("rule not found".into()));
        }
        Ok(())
    }

    fn backfill_blank_payees(
        &self,
        source: &Transaction,
        match_text: &str,
        kind: TxKind,
        category_id: Option<String>,
        dest_id: Option<String>,
    ) -> Result<(), DbError> {
        let needle = match_text.trim().to_lowercase();
        if needle.is_empty() {
            return Ok(());
        }
        let mut stmt = self.conn.prepare(
            "SELECT t.id, p.name, t.account_id, t.amount_cents
             FROM transactions t
             JOIN payees p ON p.id = t.payee_id
             WHERE t.id != ?1
               AND t.category_id IS NULL
               AND t.counterparty_account_id IS NULL
               AND t.kind = 'expense'
               AND t.id NOT IN (SELECT transaction_id FROM transaction_splits)",
        )?;
        let rows = stmt.query_map([&source.id], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, i64>(3)?,
            ))
        })?;
        let mut targets = Vec::new();
        for row in rows {
            let (id, payee, account_id, amount_cents) = row?;
            let haystack = payee.to_lowercase();
            if haystack.contains(&needle) || normalize_payee(&payee).contains(&needle) {
                targets.push((id, account_id, amount_cents));
            }
        }
        for (id, account_id, amount_cents) in targets {
            let _ = self.recast_blank_import(&id, &account_id, amount_cents, kind, category_id.clone(), dest_id.clone());
        }
        Ok(())
    }

    fn recast_blank_import(
        &self,
        transaction_id: &str,
        account_id: &str,
        amount_cents: i64,
        kind: TxKind,
        category_id: Option<String>,
        dest_id: Option<String>,
    ) -> Result<(), DbError> {
        if dest_id.as_deref() == Some(account_id) {
            return Ok(());
        }
        let source = self.account(account_id)?;
        let dest = match &dest_id {
            Some(dest_id) => Some(self.account(dest_id)?),
            None => None,
        };
        let stored_category = match kind {
            TxKind::Expense => category_id,
            TxKind::Transfer => self.transfer_category_id(dest.as_ref(), category_id)?,
            _ => None,
        };
        let category = match &stored_category {
            Some(value) => Some(self.category(value)?),
            None => None,
        };
        validate_transaction(&TxDraft {
            kind,
            amount_cents,
            source_kind: AccountKind::parse(&source.kind)?,
            dest_kind: dest
                .as_ref()
                .map(|item| AccountKind::parse(&item.kind))
                .transpose()?,
            category_kind: category
                .as_ref()
                .map(|item| CategoryKind::parse(&item.kind))
                .transpose()?,
            require_category: false,
        })?;
        self.conn.execute(
            "UPDATE transactions
             SET kind = ?1, category_id = ?2, counterparty_account_id = ?3
             WHERE id = ?4",
            params![kind.as_str(), stored_category, dest_id, transaction_id],
        )?;
        Ok(())
    }

    fn ensure_payee(&self, name: &str) -> Result<String, DbError> {
        let name = require_name(name)?;
        if let Some(existing) = self.payee_by_name(&name)? {
            if existing.name != name {
                self.conn.execute(
                    "UPDATE payees SET name = ?1 WHERE id = ?2",
                    params![name, existing.id],
                )?;
            }
            return Ok(existing.id);
        }
        let payee_id = id();
        self.conn.execute(
            "INSERT INTO payees (id, name) VALUES (?1, ?2)",
            params![payee_id, name],
        )?;
        Ok(payee_id)
    }

    fn payee(&self, payee_id: &str) -> Result<Payee, DbError> {
        self.conn
            .query_row(
                "SELECT id, name FROM payees WHERE id = ?1",
                [payee_id],
                |row| {
                    Ok(Payee {
                        id: row.get(0)?,
                        name: row.get(1)?,
                    })
                },
            )
            .optional()?
            .ok_or_else(|| DbError::Message("payee not found".into()))
    }

    fn payee_by_name(&self, name: &str) -> Result<Option<Payee>, DbError> {
        Ok(self
            .conn
            .query_row(
                "SELECT id, name FROM payees WHERE name = ?1 COLLATE NOCASE",
                [name],
                |row| {
                    Ok(Payee {
                        id: row.get(0)?,
                        name: row.get(1)?,
                    })
                },
            )
            .optional()?)
    }

    fn attach_splits(&self, transactions: &mut [Transaction]) -> Result<(), DbError> {
        if transactions.is_empty() {
            return Ok(());
        }
        let mut stmt = self.conn.prepare(
            "SELECT transaction_id, category_id, amount_cents
             FROM transaction_splits ORDER BY transaction_id, position",
        )?;
        let rows = stmt.query_map([], |row| {
            Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?, row.get::<_, i64>(2)?))
        })?;
        let mut grouped: HashMap<String, Vec<Split>> = HashMap::new();
        for row in rows {
            let (transaction_id, category_id, amount_cents) = row?;
            grouped.entry(transaction_id).or_default().push(Split {
                category_id,
                amount_cents,
            });
        }
        for transaction in transactions {
            if let Some(splits) = grouped.remove(&transaction.id) {
                transaction.splits = splits;
            }
        }
        Ok(())
    }

    fn write_splits(&self, transaction_id: &str, splits: &[NewSplit]) -> Result<(), DbError> {
        for (index, split) in splits.iter().enumerate() {
            self.conn.execute(
                "INSERT INTO transaction_splits (id, transaction_id, position, category_id, amount_cents)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                params![id(), transaction_id, (index + 1) as i64, split.category_id, split.amount_cents],
            )?;
        }
        Ok(())
    }

    fn validated_splits(
        &self,
        kind: TxKind,
        amount_cents: i64,
        splits: &[NewSplit],
    ) -> Result<Vec<NewSplit>, DbError> {
        if splits.is_empty() {
            return Ok(Vec::new());
        }
        if !matches!(kind, TxKind::Income | TxKind::Expense) {
            return Err(DbError::Message(
                "only income and expenses can be split".into(),
            ));
        }
        let mut total = 0i64;
        let mut checked = Vec::new();
        for split in splits {
            if split.amount_cents <= 0 {
                return Err(DbError::Message("a split amount must be greater than zero".into()));
            }
            let category = self.category(&split.category_id)?;
            let category_kind = CategoryKind::parse(&category.kind)?;
            let expected = if kind == TxKind::Income {
                CategoryKind::Income
            } else {
                CategoryKind::Expense
            };
            if category_kind != expected {
                return Err(DbError::Message(
                    "a split category has to match the transaction".into(),
                ));
            }
            total += split.amount_cents;
            checked.push(NewSplit {
                category_id: category.id,
                amount_cents: split.amount_cents,
            });
        }
        if total != amount_cents {
            return Err(DbError::Message(
                "split amounts have to add up to the transaction".into(),
            ));
        }
        Ok(checked)
    }

    fn category_actual(&self, category_id: &str, kind: &str, start: &str, end: &str) -> Result<i64, DbError> {
        self.conn
            .query_row(
                "SELECT COALESCE(SUM(amount_cents), 0) FROM (
                    SELECT amount_cents FROM transactions
                    WHERE category_id = ?1 AND kind = ?2 AND posted_on >= ?3 AND posted_on < ?4
                    UNION ALL
                    SELECT s.amount_cents FROM transaction_splits s
                    JOIN transactions t ON t.id = s.transaction_id
                    WHERE s.category_id = ?1 AND t.kind = ?2 AND t.posted_on >= ?3 AND t.posted_on < ?4
                 )",
                params![category_id, kind, start, end],
                |row| row.get(0),
            )
            .map_err(DbError::from)
    }

    fn rolled_actual(&self, category_id: &str, kind: &str, start: &str, end: &str) -> Result<i64, DbError> {
        let mut total = self.category_actual(category_id, kind, start, end)?;
        let mut stmt = self.conn.prepare(
            "SELECT id, kind FROM categories WHERE budget_category_id = ?1",
        )?;
        let children = stmt
            .query_map([category_id], |row| Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?)))?
            .collect::<Result<Vec<_>, _>>()?;
        for (child_id, child_kind) in children {
            if child_kind == kind {
                total += self.category_actual(&child_id, kind, start, end)?;
            }
        }
        Ok(total)
    }

    pub fn amounts_by_month(&self, kind: &str) -> Result<Vec<MonthAmount>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT substr(posted_on, 1, 7) AS period, COALESCE(SUM(amount_cents), 0)
             FROM transactions
             WHERE kind = ?1
             GROUP BY period
             ORDER BY period",
        )?;
        let rows = stmt.query_map([kind], |row| {
            Ok(MonthAmount {
                period: row.get(0)?,
                amount_cents: row.get(1)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(DbError::from)
    }

    pub fn net_worth_by_month(&self) -> Result<Vec<MonthAmount>, DbError> {
        let accounts = self.list_accounts()?;
        if accounts.is_empty() {
            return Ok(Vec::new());
        }
        let mut stmt = self.conn.prepare(
            "SELECT account_id, counterparty_account_id, kind, amount_cents, posted_on
             FROM transactions
             ORDER BY posted_on, created_at",
        )?;
        let dated = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(4)?,
                    TxEffect {
                        account_id: row.get(0)?,
                        counterparty_account_id: row.get(1)?,
                        kind: TxKind::parse(&row.get::<_, String>(2)?).unwrap_or(TxKind::Expense),
                        amount_cents: row.get(3)?,
                    },
                ))
            })?
            .collect::<Result<Vec<_>, _>>()?;
        let end = current_period();
        let start = dated
            .first()
            .and_then(|(posted, _)| posted.get(..7).map(str::to_string))
            .filter(|period| period.as_str() <= end.as_str())
            .unwrap_or_else(|| end.clone());
        let months = months_inclusive(&start, &end)?;
        let mut out = Vec::with_capacity(months.len());
        for period in months {
            let (_, bound) = period_bounds(&period)?;
            let effects: Vec<TxEffect> = dated
                .iter()
                .filter(|(posted, _)| posted.as_str() < bound.as_str())
                .map(|(_, effect)| effect.clone())
                .collect();
            let mut pairs = Vec::with_capacity(accounts.len());
            for account in &accounts {
                let kind = AccountKind::parse(&account.kind)?;
                let balance = account_balance(account.opening_balance_cents, &account.id, kind, &effects);
                pairs.push((kind, balance));
            }
            let worth = net_worth(&pairs);
            out.push(MonthAmount {
                period,
                amount_cents: worth.net_cents,
            });
        }
        Ok(out)
    }

    fn sum_kind(&self, kind: &str, start: &str, end: &str) -> Result<i64, DbError> {
        self.conn
            .query_row(
                "SELECT COALESCE(SUM(amount_cents), 0) FROM transactions
                 WHERE kind = ?1 AND posted_on >= ?2 AND posted_on < ?3",
                params![kind, start, end],
                |row| row.get(0),
            )
            .map_err(DbError::from)
    }

    fn sum_kind_excluding_debt(&self, kind: &str, start: &str, end: &str) -> Result<i64, DbError> {
        self.conn
            .query_row(
                "SELECT COALESCE(SUM(t.amount_cents), 0)
                 FROM transactions t
                 JOIN accounts a ON a.id = t.account_id
                 WHERE t.kind = ?1
                   AND t.posted_on >= ?2
                   AND t.posted_on < ?3
                   AND a.kind NOT IN ('credit', 'loan')",
                params![kind, start, end],
                |row| row.get(0),
            )
            .map_err(DbError::from)
    }

    fn uncategorized(&self) -> Result<Vec<Transaction>, DbError> {
        let mut stmt = self.conn.prepare(
            "SELECT t.id, t.account_id, t.posted_on, p.name, t.amount_cents, t.kind, t.category_id,
                    t.counterparty_account_id, t.note, t.external_id
             FROM transactions t
             JOIN payees p ON p.id = t.payee_id
             WHERE t.kind = 'expense'
               AND t.category_id IS NULL
               AND NOT EXISTS (SELECT 1 FROM transaction_splits s WHERE s.transaction_id = t.id)
             ORDER BY t.posted_on, t.created_at",
        )?;
        let rows = stmt.query_map([], map_transaction)?;
        rows.collect::<Result<Vec<_>, _>>().map_err(DbError::from)
    }

    fn apply_budget_type_defaults(&self) -> Result<(), DbError> {
        let budget_type = self.settings()?.budget_type.unwrap_or_default();
        self.conn.execute("DELETE FROM allocation_rules", [])?;
        match budget_type.as_str() {
            "fifty_thirty_twenty" | "fifty_thirty_twenty_envelope" => {
                let needs = self.ensure_expense_category("Needs")?;
                let wants = self.ensure_expense_category("Wants")?;
                let savings = self.ensure_expense_category("Savings")?;
                self.insert_rule(&needs, "spending", Some(5000), None)?;
                self.insert_rule(&wants, "spending", Some(3000), None)?;
                self.insert_rule(&savings, "savings", Some(2000), None)?;
                if budget_type == "fifty_thirty_twenty_envelope" {
                    self.conn
                        .execute("UPDATE categories SET carry_over = 1 WHERE kind = 'expense'", [])?;
                } else {
                    self.conn.execute("UPDATE categories SET carry_over = 0", [])?;
                }
            }
            "pay_yourself_first" => {
                let savings = self.ensure_expense_category("Savings")?;
                self.insert_rule(&savings, "savings", Some(2000), None)?;
                self.conn.execute("UPDATE categories SET carry_over = 0", [])?;
            }
            "envelope" => {
                self.conn
                    .execute("UPDATE categories SET carry_over = 1 WHERE kind = 'expense'", [])?;
            }
            _ => {
                self.conn.execute("UPDATE categories SET carry_over = 0", [])?;
            }
        }
        Ok(())
    }

    fn ensure_expense_category(&self, name: &str) -> Result<String, DbError> {
        if let Some(existing) = self.category_by_name(name)? {
            return Ok(existing.id);
        }
        Ok(self
            .create_category(NewCategory {
                name: name.to_string(),
                kind: "expense".to_string(),
            })?
            .id)
    }

    fn insert_rule(
        &self,
        category_id: &str,
        role: &str,
        percent_bps: Option<i64>,
        amount_cents: Option<i64>,
    ) -> Result<(), DbError> {
        self.conn.execute(
            "INSERT INTO allocation_rules (id, category_id, role, percent_bps, amount_cents)
             VALUES (?1, ?2, ?3, ?4, ?5)",
            params![id(), category_id, role, percent_bps, amount_cents],
        )?;
        Ok(())
    }

    fn validate_allocations(&self, budget_type: &str, rules: &[NewAllocation]) -> Result<(), DbError> {
        if budget_type == "no_budget" || budget_type == "envelope" || budget_type == "zero_based" {
            if rules.is_empty() {
                return Ok(());
            }
            return Err(DbError::Message(
                "this budget type does not use percentage or set-aside rules".into(),
            ));
        }
        let mut seen_accounts = HashSet::new();
        let mut percent_total = 0i64;
        for rule in rules {
            let category = self.category(&rule.category_id)?;
            if category.budget_category_id.is_some() {
                return Err(DbError::Message(
                    "a rule belongs on the budget category, not a category that points at one".into(),
                ));
            }
            let role = PlanRole::parse(&rule.role)?;
            match budget_type {
                "fifty_thirty_twenty" | "fifty_thirty_twenty_envelope" => {
                    if rule.percent_bps.is_none() || rule.amount_cents.is_some() {
                        return Err(DbError::Message(
                            "a 50/30/20 rule needs a percentage and no fixed amount".into(),
                        ));
                    }
                    if !matches!(role, PlanRole::Spending | PlanRole::Savings) {
                        return Err(DbError::Message(
                            "a 50/30/20 rule is spending or savings".into(),
                        ));
                    }
                    percent_total += rule.percent_bps.unwrap_or(0);
                }
                "pay_yourself_first" => {
                    let has_percent = rule.percent_bps.is_some();
                    let has_amount = rule.amount_cents.is_some();
                    if has_percent == has_amount {
                        return Err(DbError::Message(
                            "a set-aside is either a percentage or a fixed amount".into(),
                        ));
                    }
                    if !matches!(role, PlanRole::Savings | PlanRole::DebtPaydown) {
                        return Err(DbError::Message(
                            "a set-aside is savings or debt paydown".into(),
                        ));
                    }
                }
                _ => return Err(DbError::Message("unknown budget type".into())),
            }
            for account_id in &rule.account_ids {
                if !seen_accounts.insert(account_id.clone()) {
                    return Err(DbError::Message(
                        "an account can be marked for only one rule".into(),
                    ));
                }
                let account = self.account(account_id)?;
                let kind = AccountKind::parse(&account.kind)?;
                match role {
                    PlanRole::Savings => {
                        if !kind.is_savings_like() {
                            return Err(DbError::Message(
                                "a savings rule can mark only savings or crypto accounts".into(),
                            ));
                        }
                    }
                    PlanRole::DebtPaydown => {
                        if !kind.is_debt() {
                            return Err(DbError::Message(
                                "a debt-paydown rule can mark only cards and loans".into(),
                            ));
                        }
                    }
                    PlanRole::Spending => {
                        return Err(DbError::Message(
                            "a spending rule has no linked accounts".into(),
                        ));
                    }
                }
            }
        }
        if is_percent_plan(Some(budget_type)) && percent_total != 10_000 {
            return Err(DbError::Message(
                "Percentages have to add up to 100%".into(),
            ));
        }
        Ok(())
    }

    fn summary_rules(
        &self,
        period: &str,
        start: &str,
        end: &str,
        income_cents: i64,
        settings: &Settings,
    ) -> Result<Vec<SummaryRule>, DbError> {
        let allocations = self.list_allocations()?;
        if !allocations.is_empty() {
            let percentages: Vec<i64> = if is_percent_plan(settings.budget_type.as_deref()) {
                allocate_percentages(
                    income_cents,
                    &allocations
                        .iter()
                        .map(|rule| rule.percent_bps.unwrap_or(0))
                        .collect::<Vec<_>>(),
                )
            } else {
                Vec::new()
            };
            let hybrid = is_hybrid_envelope(settings.budget_type.as_deref());
            let carryovers = if hybrid {
                self.hybrid_carryovers(period, &allocations, settings)?
            } else {
                Vec::new()
            };
            let mut rules = Vec::new();
            for (index, rule) in allocations.iter().enumerate() {
                let percentage = rule.percent_bps.is_some();
                let planned = if is_percent_plan(settings.budget_type.as_deref()) {
                    percentages.get(index).copied().unwrap_or(0)
                } else if let Some(bps) = rule.percent_bps {
                    nearest_percent(income_cents, bps)
                } else {
                    rule.amount_cents.unwrap_or(0)
                };
                let role = PlanRole::parse(&rule.role)?;
                let actual = match role {
                    PlanRole::Spending => self.rolled_actual(&rule.category_id, "expense", start, end)?,
                    PlanRole::Savings => self.savings_transfer_actual(start, end)?,
                    PlanRole::DebtPaydown => self.marked_actual(&rule.id, "debt_payment", start, end)?,
                };
                let marked_accounts = match role {
                    PlanRole::Savings => self.has_savings_destination()?,
                    PlanRole::DebtPaydown => !rule.account_ids.is_empty(),
                    PlanRole::Spending => false,
                };
                let carryover_cents = if hybrid && role != PlanRole::Savings {
                    Some(carryovers.get(index).copied().unwrap_or(0))
                } else {
                    None
                };
                let evaluation = evaluate_rule(
                    role,
                    planned,
                    actual,
                    marked_accounts,
                    income_cents,
                    percentage,
                );
                let (assigned_cents, unallocated_cents) = if hybrid {
                    let assigned = self.nested_assigned(&rule.category_id, period)?;
                    (Some(assigned), Some(planned - assigned))
                } else {
                    (None, None)
                };
                rules.push(SummaryRule {
                    category_id: rule.category_id.clone(),
                    name: rule.name.clone(),
                    role: rule.role.clone(),
                    planned_cents: planned,
                    actual_cents: actual,
                    checked: evaluation.checked,
                    met: evaluation.met,
                    difference_cents: evaluation.difference_cents,
                    assigned_cents,
                    unallocated_cents,
                    carryover_cents,
                });
            }
            return Ok(rules);
        }
        if matches!(settings.budget_type.as_deref(), Some("envelope") | Some("zero_based")) {
            let mut rules = Vec::new();
            for category in self.list_categories()? {
                if category.kind != "expense" || category.budget_category_id.is_some() {
                    continue;
                }
                let assigned = self.planned_cents(&category.id, period)?;
                let spent = self.rolled_actual(&category.id, "expense", start, end)?;
                let planned = if settings.budget_type.as_deref() == Some("envelope") && category.carry_over {
                    let carried = self.carried_in(&category, period)?;
                    carried + assigned
                } else {
                    assigned
                };
                let evaluation = evaluate_rule(PlanRole::Spending, planned, spent, false, income_cents, false);
                rules.push(SummaryRule {
                    category_id: category.id,
                    name: category.name,
                    role: "spending".into(),
                    planned_cents: planned,
                    actual_cents: spent,
                    checked: evaluation.checked,
                    met: evaluation.met,
                    difference_cents: evaluation.difference_cents,
                    assigned_cents: None,
                    unallocated_cents: None,
                    carryover_cents: None,
                });
            }
            return Ok(rules);
        }
        Ok(Vec::new())
    }

    fn has_savings_destination(&self) -> Result<bool, DbError> {
        let count: i64 = self.conn.query_row(
            "SELECT COUNT(*) FROM accounts WHERE kind IN ('savings', 'crypto')",
            [],
            |row| row.get(0),
        )?;
        Ok(count > 0)
    }

    fn savings_transfer_actual(&self, start: &str, end: &str) -> Result<i64, DbError> {
        self.conn
            .query_row(
                "SELECT COALESCE(SUM(t.amount_cents), 0)
                 FROM transactions t
                 JOIN accounts a ON a.id = t.counterparty_account_id
                 WHERE t.kind = 'transfer' AND a.kind IN ('savings', 'crypto')
                   AND t.posted_on >= ?1 AND t.posted_on < ?2",
                params![start, end],
                |row| row.get(0),
            )
            .map_err(DbError::from)
    }

    fn marked_actual(&self, rule_id: &str, kind: &str, start: &str, end: &str) -> Result<i64, DbError> {
        self.conn
            .query_row(
                "SELECT COALESCE(SUM(t.amount_cents), 0)
                 FROM transactions t
                 JOIN allocation_accounts a ON a.account_id = t.counterparty_account_id
                 WHERE a.allocation_rule_id = ?1 AND t.kind = ?2
                   AND t.posted_on >= ?3 AND t.posted_on < ?4",
                params![rule_id, kind, start, end],
                |row| row.get(0),
            )
            .map_err(DbError::from)
    }

    fn inherits_prior_plan(&self) -> Result<bool, DbError> {
        Ok(matches!(
            self.settings()?.budget_type.as_deref(),
            Some("envelope") | Some("zero_based") | Some("fifty_thirty_twenty_envelope")
        ))
    }

    fn stored_planned_cents(&self, category_id: &str, period: &str) -> Result<Option<i64>, DbError> {
        Ok(self
            .conn
            .query_row(
                "SELECT planned_cents FROM budget_lines WHERE category_id = ?1 AND period = ?2",
                params![category_id, period],
                |row| row.get(0),
            )
            .optional()?)
    }

    fn planned_cents(&self, category_id: &str, period: &str) -> Result<i64, DbError> {
        if self.inherits_prior_plan()? {
            return Ok(self
                .conn
                .query_row(
                    "SELECT planned_cents FROM budget_lines
                     WHERE category_id = ?1 AND period <= ?2
                     ORDER BY period DESC LIMIT 1",
                    params![category_id, period],
                    |row| row.get(0),
                )
                .optional()?
                .unwrap_or(0));
        }
        Ok(self.stored_planned_cents(category_id, period)?.unwrap_or(0))
    }

    fn assigned_cents(&self, period: &str) -> Result<i64, DbError> {
        if self.inherits_prior_plan()? {
            let mut assigned = 0;
            for category in self.list_categories()? {
                if category.kind != "expense" {
                    continue;
                }
                assigned += self.planned_cents(&category.id, period)?;
            }
            return Ok(assigned);
        }
        self.conn
            .query_row(
                "SELECT COALESCE(SUM(planned_cents), 0) FROM budget_lines WHERE period = ?1",
                [period],
                |row| row.get(0),
            )
            .map_err(DbError::from)
    }

    fn carried_in(&self, category: &Category, period: &str) -> Result<i64, DbError> {
        if !category.carry_over || self.is_savings_goal_category(&category.id)? {
            return Ok(0);
        }
        let earliest = self.earliest_month()?;
        let Some(earliest) = earliest else {
            return Ok(0);
        };
        if earliest.as_str() >= period {
            return Ok(0);
        }
        let mut carry = 0i64;
        for month in months_inclusive(&earliest, period)? {
            if month == period {
                break;
            }
            let (start, end) = period_bounds(&month)?;
            let assigned = self.stored_planned_cents(&category.id, &month)?.unwrap_or(0);
            let spent = self.rolled_actual(&category.id, "expense", &start, &end)?;
            carry = carry_forward(carry, assigned, spent, true);
        }
        Ok(carry)
    }

    fn earliest_month(&self) -> Result<Option<String>, DbError> {
        let line: Option<String> = self.conn.query_row(
            "SELECT MIN(period) FROM budget_lines",
            [],
            |row| row.get(0),
        )?;
        let posted: Option<String> = self.conn.query_row(
            "SELECT MIN(substr(posted_on, 1, 7)) FROM transactions",
            [],
            |row| row.get(0),
        )?;
        Ok(match (line, posted) {
            (Some(left), Some(right)) => Some(left.min(right)),
            (Some(left), None) => Some(left),
            (None, Some(right)) => Some(right),
            (None, None) => None,
        })
    }

    fn hybrid_carryovers(
        &self,
        period: &str,
        allocations: &[AllocationRule],
        settings: &Settings,
    ) -> Result<Vec<i64>, DbError> {
        let mut leftover = vec![0i64; allocations.len()];
        let Some(earliest) = self.earliest_month()? else {
            return Ok(leftover);
        };
        if earliest.as_str() >= period {
            return Ok(leftover);
        }
        let percent = is_percent_plan(settings.budget_type.as_deref());
        let bps: Vec<i64> = allocations
            .iter()
            .map(|rule| rule.percent_bps.unwrap_or(0))
            .collect();
        for month in months_inclusive(&earliest, period)? {
            if month == period {
                break;
            }
            let (start, end) = period_bounds(&month)?;
            let income = self.sum_kind("income", &start, &end)?;
            let shares = if percent {
                allocate_percentages(income, &bps)
            } else {
                Vec::new()
            };
            for (index, rule) in allocations.iter().enumerate() {
                let planned = if percent {
                    shares.get(index).copied().unwrap_or(0)
                } else if let Some(rule_bps) = rule.percent_bps {
                    nearest_percent(income, rule_bps)
                } else {
                    rule.amount_cents.unwrap_or(0)
                };
                let role = PlanRole::parse(&rule.role)?;
                if role == PlanRole::Savings {
                    leftover[index] = 0;
                    continue;
                }
                let actual = match role {
                    PlanRole::Spending => self.rolled_actual(&rule.category_id, "expense", &start, &end)?,
                    PlanRole::Savings => self.savings_transfer_actual(&start, &end)?,
                    PlanRole::DebtPaydown => self.marked_actual(&rule.id, "debt_payment", &start, &end)?,
                };
                leftover[index] = leftover[index]
                    .saturating_add(planned)
                    .saturating_sub(actual)
                    .max(0);
            }
        }
        Ok(leftover)
    }

    fn nested_assigned(&self, parent_id: &str, period: &str) -> Result<i64, DbError> {
        let mut assigned = 0;
        for category in self.list_categories()? {
            if category.budget_category_id.as_deref() != Some(parent_id) {
                continue;
            }
            assigned += self.planned_cents(&category.id, period)?;
        }
        Ok(assigned)
    }

    fn envelope_lines(&self, period: &str) -> Result<Vec<EnvelopeLine>, DbError> {
        let hybrid = is_hybrid_envelope(self.settings()?.budget_type.as_deref());
        let (start, end) = period_bounds(period)?;
        let mut lines = Vec::new();
        for category in self.list_categories()? {
            if category.kind != "expense" {
                continue;
            }
            if hybrid && category.budget_category_id.is_none() {
                continue;
            }
            let this_month_cents = self.planned_cents(&category.id, period)?;
            let last_month_cents = self.carried_in(&category, period)?;
            let actual_kind = if self.is_savings_goal_category(&category.id)? {
                "transfer"
            } else {
                "expense"
            };
            let actual_cents = self.category_actual(&category.id, actual_kind, &start, &end)?;
            lines.push(EnvelopeLine {
                category_id: category.id,
                name: category.name,
                last_month_cents,
                this_month_cents,
                total_cents: last_month_cents + this_month_cents,
                budget_category_id: category.budget_category_id,
                actual_cents,
            });
        }
        Ok(lines)
    }

    fn summary_shares(
        &self,
        period: &str,
        settings: &Settings,
        rules: &[SummaryRule],
        envelopes: &[EnvelopeLine],
    ) -> Result<(Vec<DayGroup>, Vec<WeekGroup>), DbError> {
        if !settings.use_week && !settings.use_day {
            return Ok((Vec::new(), Vec::new()));
        }
        let weekday = Weekday::parse(&settings.week_starts_on)?;
        let mut days = Vec::new();
        let mut weeks = Vec::new();
        let mut share_rows: Vec<(String, String, i64)> = Vec::new();
        for rule in rules {
            let planned = if settings.budget_type.as_deref() == Some("envelope") {
                envelopes
                    .iter()
                    .find(|line| line.category_id == rule.category_id)
                    .map(|line| line.total_cents)
                    .unwrap_or(rule.planned_cents)
            } else {
                rule.planned_cents
            };
            share_rows.push((rule.category_id.clone(), rule.name.clone(), planned));
        }
        if is_hybrid_envelope(settings.budget_type.as_deref()) {
            for line in envelopes {
                share_rows.push((
                    line.category_id.clone(),
                    line.name.clone(),
                    line.total_cents,
                ));
            }
        }
        for (category_id, name, planned) in share_rows {
            let shares = month_shares(period, weekday, planned)?;
            if settings.use_day {
                days.push(DayGroup {
                    category_id: category_id.clone(),
                    name: name.clone(),
                    days: shares
                        .days
                        .into_iter()
                        .map(|day| DayPoint {
                            date: day.date,
                            planned_cents: day.planned_cents,
                        })
                        .collect(),
                });
            }
            if settings.use_week {
                weeks.push(WeekGroup {
                    category_id,
                    name,
                    weeks: shares
                        .weeks
                        .into_iter()
                        .map(|week| WeekPoint {
                            start: week.start,
                            end: week.end,
                            planned_cents: week.planned_cents,
                        })
                        .collect(),
                });
            }
        }
        Ok((days, weeks))
    }

    fn assignment_check(
        &self,
        settings: &Settings,
        income_cents: i64,
        period: &str,
    ) -> Result<Option<AssignmentCheck>, DbError> {
        let kind = settings.budget_type.as_deref();
        if kind != Some("zero_based") && kind != Some("envelope") {
            return Ok(None);
        }
        let assigned = self.assigned_cents(period)?;
        let difference = assigned - income_cents;
        let met = if kind == Some("zero_based") {
            difference == 0
        } else {
            difference <= 0
        };
        Ok(Some(AssignmentCheck {
            assigned_cents: assigned,
            income_cents,
            met,
            difference_cents: difference.abs(),
        }))
    }

    fn enforce_assignment_cap(&self, period: &str, lines: &[(String, i64)]) -> Result<(), DbError> {
        let settings = self.settings()?;
        let Some(budget_type) = settings.budget_type.as_deref() else {
            return Ok(());
        };
        if budget_type != "zero_based" {
            return Ok(());
        }
        let (start, end) = period_bounds(period)?;
        let income = self.sum_kind("income", &start, &end)?;
        let mut totals: HashMap<String, i64> = HashMap::new();
        {
            let mut stmt = self.conn.prepare(
                "SELECT category_id, planned_cents FROM budget_lines WHERE period = ?1",
            )?;
            let rows = stmt.query_map([period], |row| Ok((row.get::<_, String>(0)?, row.get::<_, i64>(1)?)))?;
            for row in rows {
                let (category_id, amount) = row?;
                totals.insert(category_id, amount);
            }
        }
        for (category_id, amount) in lines {
            totals.insert(category_id.clone(), *amount);
        }
        let assigned: i64 = totals.values().sum();
        if budget_type == "zero_based" && assigned != income {
            return Err(DbError::Message(
                "the assigned amounts have to equal this month's income".into(),
            ));
        }
        Ok(())
    }
}

fn parse_budget_type(value: &str) -> Result<String, DbError> {
    match value {
        "fifty_thirty_twenty"
        | "fifty_thirty_twenty_envelope"
        | "envelope"
        | "pay_yourself_first"
        | "no_budget"
        | "zero_based" => Ok(value.to_string()),
        _ => Err(DbError::Message("unknown budget type".into())),
    }
}

fn is_percent_plan(budget_type: Option<&str>) -> bool {
    matches!(
        budget_type,
        Some("fifty_thirty_twenty") | Some("fifty_thirty_twenty_envelope")
    )
}

fn is_hybrid_envelope(budget_type: Option<&str>) -> bool {
    budget_type == Some("fifty_thirty_twenty_envelope")
}

fn uses_envelope_carry(budget_type: Option<&str>) -> bool {
    matches!(
        budget_type,
        Some("envelope") | Some("fifty_thirty_twenty_envelope")
    )
}

fn resolve_crypto_amount(
    kind: AccountKind,
    requested: Option<Option<String>>,
    current: Option<String>,
) -> Result<Option<String>, DbError> {
    if kind != AccountKind::Crypto {
        return Ok(None);
    }
    let raw = match requested {
        Some(Some(value)) => value,
        Some(None) | None => current.unwrap_or_else(|| "0".into()),
    };
    parse_crypto_amount(&raw).map(Some).map_err(|err| DbError::Message(err.to_string()))
}

fn validate_credit_limit(kind: AccountKind, limit: Option<i64>) -> Result<Option<i64>, DbError> {
    let Some(limit) = limit else {
        return Ok(None);
    };
    if kind != AccountKind::Credit {
        return Err(DbError::Message(
            "only a credit card can have a credit limit".into(),
        ));
    }
    if limit <= 0 {
        return Err(DbError::Message(
            "a credit limit must be greater than zero".into(),
        ));
    }
    Ok(Some(limit))
}

fn map_account(row: &rusqlite::Row<'_>) -> rusqlite::Result<Account> {
    Ok(Account {
        id: row.get(0)?,
        name: row.get(1)?,
        kind: row.get(2)?,
        opening_balance_cents: row.get(3)?,
        external_id: row.get(4)?,
        credit_limit_cents: row.get(5)?,
        closed: row.get::<_, i64>(6)? == 1,
        category_id: row.get(7)?,
        crypto_amount: row.get(8)?,
    })
}

fn map_category(row: &rusqlite::Row<'_>) -> rusqlite::Result<Category> {
    Ok(Category {
        id: row.get(0)?,
        name: row.get(1)?,
        kind: row.get(2)?,
        budget_category_id: row.get(3)?,
        hidden: row.get::<_, i64>(4)? == 1,
        carry_over: row.get::<_, i64>(5)? == 1,
    })
}

fn map_transaction(row: &rusqlite::Row<'_>) -> rusqlite::Result<Transaction> {
    Ok(Transaction {
        id: row.get(0)?,
        account_id: row.get(1)?,
        posted_on: row.get(2)?,
        payee: row.get(3)?,
        amount_cents: row.get(4)?,
        kind: row.get(5)?,
        category_id: row.get(6)?,
        counterparty_account_id: row.get(7)?,
        note: row.get(8)?,
        external_id: row.get(9)?,
        splits: Vec::new(),
    })
}

fn sqlite_path(path: &Path) -> String {
    path.to_string_lossy().replace('\\', "/").replace('\'', "''")
}

fn is_backup_date(value: &str) -> bool {
    let bytes = value.as_bytes();
    bytes.len() == 10
        && bytes[4] == b'-'
        && bytes[7] == b'-'
        && bytes.iter().enumerate().all(|(i, byte)| {
            if i == 4 || i == 7 {
                true
            } else {
                byte.is_ascii_digit()
            }
        })
}

fn remove_sidecars(live: &Path) {
    for suffix in ["-wal", "-shm"] {
        let mut name = live.as_os_str().to_os_string();
        name.push(suffix);
        let _ = std::fs::remove_file(PathBuf::from(name));
    }
}

fn require_name(value: &str) -> Result<String, DbError> {
    let trimmed = value.trim();
    if trimmed.is_empty() {
        Err(DbError::Message("a name is required".into()))
    } else {
        Ok(trimmed.to_string())
    }
}

fn push_error(report: &mut ImportReport, message: &str) {
    if report.errors.len() < 20 {
        report.errors.push(message.to_string());
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_db() -> Db {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("budget-test-{nanos}"));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("budget.db");
        let db = Db::open(&path).unwrap();
        db.migrate().unwrap();
        db
    }

    #[test]
    fn expense_counts_against_the_monthly_plan() {
        let db = temp_db();
        let account = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let groceries = db
            .create_category(NewCategory {
                name: "Groceries".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.set_budget("2026-12", &[(groceries.id.clone(), 20000)])
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: account.id,
            posted_on: "2026-12-08".into(),
            payee: "Market".into(),
            amount_cents: 4500,
            kind: "expense".into(),
            category_id: Some(groceries.id.clone()),
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: true,
            splits: Vec::new(),
        })
        .unwrap();
        let lines = db.budget("2026-12").unwrap();
        let line = lines.iter().find(|line| line.category_id == groceries.id).unwrap();
        assert_eq!(line.planned_cents, 20000);
        assert_eq!(line.actual_cents, 4500);
        let balance = db.balances().unwrap()[0].1;
        assert_eq!(balance, -4500);
    }

    #[test]
    fn recast_expense_to_transfer_moves_money_without_spending() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 10_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let savings = db
            .create_account(NewAccount {
                name: "Savings".into(),
                kind: "savings".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let groceries = db
            .create_category(NewCategory {
                name: "Groceries".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.set_budget("2026-12", &[(groceries.id.clone(), 20000)])
            .unwrap();
        let tx = db
            .create_transaction(NewTransaction {
                account_id: checking.id.clone(),
                posted_on: "2026-12-08".into(),
                payee: "Transfer to savings".into(),
                amount_cents: 2500,
                kind: "expense".into(),
                category_id: Some(groceries.id.clone()),
                counterparty_account_id: None,
                note: String::new(),
                external_id: None,
                require_category: false,
                splits: Vec::new(),
            })
            .unwrap();
        db.update_transaction(
            &tx.id,
            None,
            None,
            None,
            None,
            Some("transfer".into()),
            Some(Some(savings.id.clone())),
            None,
        )
        .unwrap();
        let updated = db.transaction(&tx.id).unwrap();
        assert_eq!(updated.kind, "transfer");
        assert_eq!(updated.category_id, None);
        assert_eq!(updated.counterparty_account_id.as_deref(), Some(savings.id.as_str()));
        let lines = db.budget("2026-12").unwrap();
        let line = lines.iter().find(|line| line.category_id == groceries.id).unwrap();
        assert_eq!(line.actual_cents, 0);
        let balances = db.balances().unwrap();
        let checking_balance = balances.iter().find(|(account, _)| account.id == checking.id).unwrap().1;
        let savings_balance = balances.iter().find(|(account, _)| account.id == savings.id).unwrap().1;
        assert_eq!(checking_balance, 7500);
        assert_eq!(savings_balance, 2500);
    }

    #[test]
    fn recast_to_transfer_requires_a_destination() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let tx = db
            .create_transaction(NewTransaction {
                account_id: checking.id,
                posted_on: "2026-12-08".into(),
                payee: "Move".into(),
                amount_cents: 100,
                kind: "expense".into(),
                category_id: None,
                counterparty_account_id: None,
                note: String::new(),
                external_id: None,
                require_category: false,
                splits: Vec::new(),
            })
            .unwrap();
        let err = db
            .update_transaction(&tx.id, None, None, None, None, Some("transfer".into()), None, None)
            .unwrap_err();
        assert!(err.to_string().contains("destination"));
    }

    #[test]
    fn import_applies_a_learned_payee_category() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let dining = db
            .create_category(NewCategory {
                name: "Dining".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id.clone(),
            posted_on: "2026-12-01".into(),
            payee: "Starbucks".into(),
            amount_cents: 500,
            kind: "expense".into(),
            category_id: Some(dining.id.clone()),
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        let report = db
            .apply_import(&[ImportRow {
                account_id: checking.id.clone(),
                posted_on: "2026-12-08".into(),
                payee: "STARBUCKS #1234".into(),
                amount_cents: 650,
                kind: TxKind::Expense,
                category_id: None,
                counterparty_account_id: None,
                external_id: "simplefin:sb2".into(),
            }])
            .unwrap();
        assert_eq!(report.added, 1);
        let imported = db
            .list_transactions(None, None)
            .unwrap()
            .into_iter()
            .find(|tx| tx.external_id.as_deref() == Some("simplefin:sb2"))
            .unwrap();
        assert_eq!(imported.payee, "STARBUCKS #1234");
        assert_eq!(imported.category_id.as_deref(), Some(dining.id.as_str()));
        assert_eq!(imported.kind, "expense");
    }

    #[test]
    fn contains_match_rule_categorizes_varying_payees() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let investing = db
            .create_category(NewCategory {
                name: "Investing".into(),
                kind: "expense".into(),
            })
            .unwrap();
        let first = db
            .create_transaction(NewTransaction {
                account_id: checking.id.clone(),
                posted_on: "2026-12-01".into(),
                payee: "Coinbase 2026-12-01 BTC".into(),
                amount_cents: 1000,
                kind: "expense".into(),
                category_id: Some(investing.id.clone()),
                counterparty_account_id: None,
                note: String::new(),
                external_id: Some("simplefin:cb1".into()),
                require_category: false,
                splits: Vec::new(),
            })
            .unwrap();
        db.update_transaction(
            &first.id,
            None,
            None,
            None,
            None,
            None,
            None,
            Some("Coinbase".into()),
        )
        .unwrap();
        db.apply_import(&[
            ImportRow {
                account_id: checking.id.clone(),
                posted_on: "2026-12-02".into(),
                payee: "Coinbase 2026-12-02 ETH".into(),
                amount_cents: 800,
                kind: TxKind::Expense,
                category_id: None,
                counterparty_account_id: None,
                external_id: "simplefin:cb2".into(),
            },
            ImportRow {
                account_id: checking.id.clone(),
                posted_on: "2026-12-03".into(),
                payee: "COINBASE PRO".into(),
                amount_cents: 500,
                kind: TxKind::Expense,
                category_id: None,
                counterparty_account_id: None,
                external_id: "simplefin:cb3".into(),
            },
        ])
        .unwrap();
        let txs = db.list_transactions(None, None).unwrap();
        let second = txs.iter().find(|tx| tx.external_id.as_deref() == Some("simplefin:cb2")).unwrap();
        let third = txs.iter().find(|tx| tx.external_id.as_deref() == Some("simplefin:cb3")).unwrap();
        assert_eq!(second.category_id.as_deref(), Some(investing.id.as_str()));
        assert_eq!(third.category_id.as_deref(), Some(investing.id.as_str()));
        let rules = db.list_payee_rules().unwrap();
        let coinbase = rules
            .iter()
            .find(|rule| rule.match_text == "Coinbase")
            .unwrap();
        assert_eq!(coinbase.kind, "expense");
        assert_eq!(coinbase.category_name.as_deref(), Some("Investing"));
        db.delete_payee_rule(&coinbase.id).unwrap();
        assert!(db
            .list_payee_rules()
            .unwrap()
            .iter()
            .all(|rule| rule.match_text != "Coinbase"));
    }

    #[test]
    fn import_leaves_an_unknown_payee_uncategorized() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        db.apply_import(&[ImportRow {
            account_id: checking.id,
            posted_on: "2026-12-08".into(),
            payee: "New Shop".into(),
            amount_cents: 900,
            kind: TxKind::Expense,
            category_id: None,
            counterparty_account_id: None,
            external_id: "simplefin:new".into(),
        }])
        .unwrap();
        let imported = db.list_transactions(None, None).unwrap().pop().unwrap();
        assert_eq!(imported.category_id, None);
        assert_eq!(imported.kind, "expense");
    }

    #[test]
    fn import_applies_rules_to_existing_uncategorized_rows() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let dining = db
            .create_category(NewCategory {
                name: "Dining".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.apply_import(&[ImportRow {
            account_id: checking.id.clone(),
            posted_on: "2026-12-08".into(),
            payee: "STARBUCKS #1234".into(),
            amount_cents: 650,
            kind: TxKind::Expense,
            category_id: None,
            counterparty_account_id: None,
            external_id: "simplefin:sb2".into(),
        }])
        .unwrap();
        let first = db
            .create_transaction(NewTransaction {
                account_id: checking.id.clone(),
                posted_on: "2026-12-01".into(),
                payee: "Starbucks".into(),
                amount_cents: 500,
                kind: "expense".into(),
                category_id: Some(dining.id.clone()),
                counterparty_account_id: None,
                note: String::new(),
                external_id: None,
                require_category: false,
                splits: Vec::new(),
            })
            .unwrap();
        db.update_transaction(
            &first.id,
            None,
            None,
            None,
            None,
            None,
            None,
            Some("Starbucks".into()),
        )
        .unwrap();
        db.apply_import(&[ImportRow {
            account_id: checking.id.clone(),
            posted_on: "2026-12-08".into(),
            payee: "STARBUCKS #1234".into(),
            amount_cents: 650,
            kind: TxKind::Expense,
            category_id: None,
            counterparty_account_id: None,
            external_id: "simplefin:sb2".into(),
        }])
        .unwrap();
        let imported = db
            .list_transactions(None, None)
            .unwrap()
            .into_iter()
            .find(|tx| tx.external_id.as_deref() == Some("simplefin:sb2"))
            .unwrap();
        assert_eq!(imported.category_id.as_deref(), Some(dining.id.as_str()));
        assert_eq!(imported.kind, "expense");
    }

    #[test]
    fn recast_debt_payment_fills_a_blank_sibling_payee() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 20_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let card = db
            .create_account(NewAccount {
                name: "Visa".into(),
                kind: "credit".into(),
                opening_balance_cents: 5_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let first = db
            .create_transaction(NewTransaction {
                account_id: checking.id.clone(),
                posted_on: "2026-12-01".into(),
                payee: "PAYMENT THANK YOU".into(),
                amount_cents: 2000,
                kind: "expense".into(),
                category_id: None,
                counterparty_account_id: None,
                note: String::new(),
                external_id: Some("simplefin:pay1".into()),
                require_category: false,
                splits: Vec::new(),
            })
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id.clone(),
            posted_on: "2026-12-08".into(),
            payee: "Payment Thank You".into(),
            amount_cents: 1500,
            kind: "expense".into(),
            category_id: None,
            counterparty_account_id: None,
            note: String::new(),
            external_id: Some("simplefin:pay2".into()),
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        db.update_transaction(
            &first.id,
            None,
            None,
            None,
            None,
            Some("debt_payment".into()),
            Some(Some(card.id.clone())),
            None,
        )
        .unwrap();
        let sibling = db
            .list_transactions(None, None)
            .unwrap()
            .into_iter()
            .find(|tx| tx.external_id.as_deref() == Some("simplefin:pay2"))
            .unwrap();
        assert_eq!(sibling.kind, "debt_payment");
        assert_eq!(sibling.counterparty_account_id.as_deref(), Some(card.id.as_str()));
        assert_eq!(sibling.category_id, None);
    }

    #[test]
    fn account_kind_can_change_from_checking_to_credit() {
        let db = temp_db();
        let account = db
            .create_account(NewAccount {
                name: "Visa".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: account.id.clone(),
            posted_on: "2026-12-08".into(),
            payee: "Store".into(),
            amount_cents: 1200,
            kind: "expense".into(),
            category_id: None,
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        let updated = db
            .update_account(&account.id, None, None, None, None, Some("credit".into()), None, None)
            .unwrap();
        assert_eq!(updated.kind, "credit");
        assert_eq!(db.balances().unwrap()[0].1, 1200);
    }

    #[test]
    fn account_kind_rejects_income_on_a_credit_card() {
        let db = temp_db();
        let account = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: account.id.clone(),
            posted_on: "2026-12-08".into(),
            payee: "Pay".into(),
            amount_cents: 500,
            kind: "income".into(),
            category_id: None,
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        let err = db
            .update_account(&account.id, None, None, None, None, Some("credit".into()), None, None)
            .unwrap_err();
        assert!(err.to_string().contains("income"));
    }

    #[test]
    fn ignore_does_not_count_as_spending() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 10_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let groceries = db
            .create_category(NewCategory {
                name: "Groceries".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.set_budget("2026-12", &[(groceries.id.clone(), 20000)])
            .unwrap();
        let tx = db
            .create_transaction(NewTransaction {
                account_id: checking.id.clone(),
                posted_on: "2026-12-08".into(),
                payee: "Payment Thank You".into(),
                amount_cents: 2500,
                kind: "expense".into(),
                category_id: Some(groceries.id.clone()),
                counterparty_account_id: None,
                note: String::new(),
                external_id: None,
                require_category: false,
                splits: Vec::new(),
            })
            .unwrap();
        db.update_transaction(
            &tx.id,
            None,
            None,
            None,
            None,
            Some("ignore".into()),
            None,
            None,
        )
        .unwrap();
        let lines = db.budget("2026-12").unwrap();
        let line = lines.iter().find(|line| line.category_id == groceries.id).unwrap();
        assert_eq!(line.actual_cents, 0);
        assert_eq!(db.balances().unwrap()[0].1, 10_000);
    }

    #[test]
    fn import_skips_a_duplicate_external_id() {
        let db = temp_db();
        let account = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let row = ImportRow {
            account_id: account.id,
            posted_on: "2026-12-01".into(),
            payee: "Cafe".into(),
            amount_cents: 300,
            kind: TxKind::Expense,
            category_id: None,
            counterparty_account_id: None,
            external_id: "csv:cafe".into(),
        };
        let first = db.apply_import(std::slice::from_ref(&row)).unwrap();
        let second = db.apply_import(&[row]).unwrap();
        assert_eq!(first.added, 1);
        assert_eq!(second.skipped, 1);
        assert_eq!(db.list_transactions(None, None).unwrap().len(), 1);
    }

    #[test]
    fn payee_text_is_stored_as_a_payee_and_the_summary_uses_month_income() {
        let db = temp_db();
        let account = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 10_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        db.update_settings(&SettingsUpdate {
            budget_type: Some("fifty_thirty_twenty".into()),
            use_day: Some(true),
            ..SettingsUpdate::default()
        })
        .unwrap();
        db.create_transaction(NewTransaction {
            account_id: account.id,
            posted_on: "2026-04-02".into(),
            payee: "Paycheck".into(),
            amount_cents: 100_000,
            kind: "income".into(),
            category_id: None,
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        let payees = db.list_payees().unwrap();
        assert_eq!(payees.len(), 1);
        assert_eq!(payees[0].name, "Paycheck");
        let summary = db.summary("2026-04").unwrap();
        assert_eq!(summary.income_cents, 100_000);
        assert_eq!(summary.uncategorized.len(), 0);
        let needs = summary.rules.iter().find(|rule| rule.name == "Needs").unwrap();
        assert_eq!(needs.planned_cents, 50_000);
        assert!(!summary.days.is_empty());
        assert_eq!(
            summary.days[0].days.iter().map(|day| day.planned_cents).sum::<i64>(),
            summary.days[0].days.first().map(|_| needs.planned_cents).unwrap_or(0)
        );
        let savings = summary.rules.iter().find(|rule| rule.name == "Savings").unwrap();
        assert!(!savings.checked);
    }

    #[test]
    fn ensure_payee_keeps_the_spelling_the_user_typed() {
        let db = temp_db();
        db.create_payee("JOb").unwrap();
        let payee = db.create_payee("job").unwrap();
        assert_eq!(payee.name, "job");
        assert_eq!(db.list_payees().unwrap().len(), 1);
    }

    #[test]
    fn envelope_unallocated_ignores_income_on_credit_and_loans() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let card = db
            .create_account(NewAccount {
                name: "Card".into(),
                kind: "credit".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        db.update_settings(&SettingsUpdate {
            budget_type: Some("envelope".into()),
            ..SettingsUpdate::default()
        })
        .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id,
            posted_on: "2026-04-02".into(),
            payee: "Paycheck".into(),
            amount_cents: 100_000,
            kind: "income".into(),
            category_id: None,
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        let payee_id = db.ensure_payee("Refund").unwrap();
        db.conn
            .execute(
                "INSERT INTO transactions (
                    id, account_id, posted_on, payee_id, amount_cents, kind, category_id,
                    counterparty_account_id, note, external_id, created_at
                 ) VALUES (?1, ?2, ?3, ?4, ?5, 'income', NULL, NULL, '', NULL, ?6)",
                params![id(), card.id, "2026-04-03", payee_id, 50_000i64, now_stamp()],
            )
            .unwrap();
        let summary = db.summary("2026-04").unwrap();
        assert_eq!(summary.income_cents, 150_000);
        let assignment = summary.assignment.unwrap();
        assert_eq!(assignment.income_cents, 100_000);
    }

    #[test]
    fn envelope_unsaved_month_uses_the_previous_plan() {
        let db = temp_db();
        let groceries = db
            .create_category(NewCategory {
                name: "Groceries".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.update_settings(&SettingsUpdate {
            budget_type: Some("envelope".into()),
            ..SettingsUpdate::default()
        })
        .unwrap();
        db.set_budget("2026-04", &[(groceries.id.clone(), 12_000)])
            .unwrap();
        let may = db.summary("2026-05").unwrap();
        let envelope = may
            .envelopes
            .iter()
            .find(|line| line.category_id == groceries.id)
            .unwrap();
        assert_eq!(envelope.this_month_cents, 12_000);
        assert_eq!(may.assignment.as_ref().unwrap().assigned_cents, 12_000);
        db.set_budget("2026-05", &[(groceries.id.clone(), 8_000)])
            .unwrap();
        assert_eq!(
            db.summary("2026-04")
                .unwrap()
                .envelopes
                .iter()
                .find(|line| line.category_id == groceries.id)
                .unwrap()
                .this_month_cents,
            12_000
        );
        assert_eq!(
            db.summary("2026-06")
                .unwrap()
                .envelopes
                .iter()
                .find(|line| line.category_id == groceries.id)
                .unwrap()
                .this_month_cents,
            8_000
        );
    }

    #[test]
    fn unused_accounts_are_deleted_and_used_accounts_are_closed() {
        let db = temp_db();
        let spare = db
            .create_account(NewAccount {
                name: "Spare".into(),
                kind: "cash".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id.clone(),
            posted_on: "2026-04-02".into(),
            payee: "Paycheck".into(),
            amount_cents: 100,
            kind: "income".into(),
            category_id: None,
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        assert!(db.delete_account(&spare.id).unwrap().is_none());
        assert!(db.account(&spare.id).is_err());
        let closed = db.delete_account(&checking.id).unwrap().unwrap();
        assert!(closed.closed);
        assert!(db
            .create_transaction(NewTransaction {
                account_id: checking.id,
                posted_on: "2026-04-03".into(),
                payee: "More".into(),
                amount_cents: 50,
                kind: "income".into(),
                category_id: None,
                counterparty_account_id: None,
                note: String::new(),
                external_id: None,
                require_category: false,
                splits: Vec::new(),
            })
            .is_err());
    }

    fn hybrid_file() -> (Db, String, String) {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        db.update_settings(&SettingsUpdate {
            budget_type: Some("fifty_thirty_twenty_envelope".into()),
            ..SettingsUpdate::default()
        })
        .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id.clone(),
            posted_on: "2026-04-02".into(),
            payee: "Paycheck".into(),
            amount_cents: 400_000,
            kind: "income".into(),
            category_id: None,
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        let needs = db.category_by_name("Needs").unwrap().unwrap();
        let groceries = db
            .create_category(NewCategory {
                name: "Groceries".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.update_category(
            &groceries.id,
            &CategoryUpdate {
                name: None,
                budget_category_id: Some(Some(needs.id.clone())),
                hidden: None,
                carry_over: None,
            },
        )
        .unwrap();
        (db, groceries.id, checking.id)
    }

    #[test]
    fn fifty_thirty_envelope_defaults_and_nested_leftover() {
        let (db, groceries_id, _) = hybrid_file();
        assert!(db.settings().unwrap().budget_type.as_deref() == Some("fifty_thirty_twenty_envelope"));
        let groceries = db.category(&groceries_id).unwrap();
        assert!(groceries.carry_over);
        db.set_budget("2026-04", &[(groceries_id.clone(), 100_000)])
            .unwrap();
        let summary = db.summary("2026-04").unwrap();
        let needs = summary.rules.iter().find(|rule| rule.name == "Needs").unwrap();
        assert_eq!(needs.planned_cents, 200_000);
        assert_eq!(needs.assigned_cents, Some(100_000));
        assert_eq!(needs.unallocated_cents, Some(100_000));
        let envelope = summary
            .envelopes
            .iter()
            .find(|line| line.category_id == groceries_id)
            .unwrap();
        assert_eq!(envelope.this_month_cents, 100_000);
        assert_eq!(envelope.budget_category_id.as_deref(), Some(needs.category_id.as_str()));
        assert!(summary.assignment.is_none());
    }

    #[test]
    fn choosing_hybrid_reuses_existing_bucket_categories() {
        let db = temp_db();
        let needs = db
            .create_category(NewCategory {
                name: "Needs".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.update_settings(&SettingsUpdate {
            budget_type: Some("fifty_thirty_twenty_envelope".into()),
            ..SettingsUpdate::default()
        })
        .unwrap();
        assert_eq!(db.category_by_name("Needs").unwrap().unwrap().id, needs.id);
        let err = db
            .create_category(NewCategory {
                name: "Needs".into(),
                kind: "expense".into(),
            })
            .unwrap_err();
        assert!(err.to_string().contains("already exists"));
        assert_eq!(db.list_allocations().unwrap().len(), 3);
    }

    #[test]
    fn fifty_thirty_envelope_allows_over_assign_and_inherits() {
        let (db, groceries_id, _) = hybrid_file();
        db.set_budget("2026-04", &[(groceries_id.clone(), 250_000)])
            .unwrap();
        let april = db.summary("2026-04").unwrap();
        let needs = april.rules.iter().find(|rule| rule.name == "Needs").unwrap();
        assert_eq!(needs.unallocated_cents, Some(-50_000));
        let may = db.summary("2026-05").unwrap();
        let envelope = may
            .envelopes
            .iter()
            .find(|line| line.category_id == groceries_id)
            .unwrap();
        assert_eq!(envelope.this_month_cents, 250_000);
    }

    #[test]
    fn fifty_thirty_envelope_carry_and_parent_actual() {
        let (db, groceries_id, checking_id) = hybrid_file();
        db.set_budget("2026-04", &[(groceries_id.clone(), 10_000)])
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking_id.clone(),
            posted_on: "2026-04-10".into(),
            payee: "Market".into(),
            amount_cents: 2_000,
            kind: "expense".into(),
            category_id: Some(groceries_id.clone()),
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: true,
            splits: Vec::new(),
        })
        .unwrap();
        let april = db.summary("2026-04").unwrap();
        let needs = april.rules.iter().find(|rule| rule.name == "Needs").unwrap();
        assert_eq!(needs.actual_cents, 2_000);
        let may = db.summary("2026-05").unwrap();
        let envelope = may
            .envelopes
            .iter()
            .find(|line| line.category_id == groceries_id)
            .unwrap();
        assert_eq!(envelope.last_month_cents, 8_000);
        let may_needs = may.rules.iter().find(|rule| rule.name == "Needs").unwrap();
        assert_eq!(may_needs.carryover_cents, Some(198_000));
        db.create_transaction(NewTransaction {
            account_id: checking_id.clone(),
            posted_on: "2026-05-02".into(),
            payee: "Paycheck".into(),
            amount_cents: 400_000,
            kind: "income".into(),
            category_id: None,
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        let june_needs = db
            .summary("2026-06")
            .unwrap()
            .rules
            .into_iter()
            .find(|rule| rule.name == "Needs")
            .unwrap();
        assert_eq!(june_needs.carryover_cents, Some(398_000));
        db.update_category(
            &groceries_id,
            &CategoryUpdate {
                name: None,
                budget_category_id: None,
                hidden: None,
                carry_over: Some(false),
            },
        )
        .unwrap();
        let may_off = db.summary("2026-05").unwrap();
        let envelope_off = may_off
            .envelopes
            .iter()
            .find(|line| line.category_id == groceries_id)
            .unwrap();
        assert_eq!(envelope_off.last_month_cents, 0);
    }

    #[test]
    fn hybrid_overspend_does_not_carry_negative() {
        let (db, groceries_id, checking_id) = hybrid_file();
        db.create_transaction(NewTransaction {
            account_id: checking_id,
            posted_on: "2026-04-10".into(),
            payee: "Market".into(),
            amount_cents: 300_000,
            kind: "expense".into(),
            category_id: Some(groceries_id),
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: true,
            splits: Vec::new(),
        })
        .unwrap();
        let may_needs = db
            .summary("2026-05")
            .unwrap()
            .rules
            .into_iter()
            .find(|rule| rule.name == "Needs")
            .unwrap();
        assert_eq!(may_needs.carryover_cents, Some(0));
    }

    #[test]
    fn savings_does_not_rollover() {
        let (db, _, _) = hybrid_file();
        let savings = db.category_by_name("Savings").unwrap().unwrap();
        let goal = db
            .create_category(NewCategory {
                name: "Emergency".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.update_category(
            &goal.id,
            &CategoryUpdate {
                name: None,
                budget_category_id: Some(Some(savings.id.clone())),
                hidden: None,
                carry_over: Some(true),
            },
        )
        .unwrap();
        db.set_budget("2026-04", &[(goal.id.clone(), 50_000)]).unwrap();
        let may = db.summary("2026-05").unwrap();
        let may_savings = may.rules.iter().find(|rule| rule.name == "Savings").unwrap();
        assert_eq!(may_savings.carryover_cents, None);
        let envelope = may
            .envelopes
            .iter()
            .find(|line| line.category_id == goal.id)
            .unwrap();
        assert_eq!(envelope.last_month_cents, 0);
    }

    #[test]
    fn savings_rule_counts_transfers_into_every_savings_account() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 100_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let emergency = db
            .create_account(NewAccount {
                name: "Emergency".into(),
                kind: "savings".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let vacation = db
            .create_account(NewAccount {
                name: "Vacation".into(),
                kind: "savings".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        db.update_settings(&SettingsUpdate {
            budget_type: Some("fifty_thirty_twenty".into()),
            ..SettingsUpdate::default()
        })
        .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id.clone(),
            posted_on: "2026-04-02".into(),
            payee: "Paycheck".into(),
            amount_cents: 100_000,
            kind: "income".into(),
            category_id: None,
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id.clone(),
            posted_on: "2026-04-03".into(),
            payee: "Save".into(),
            amount_cents: 10_000,
            kind: "transfer".into(),
            category_id: None,
            counterparty_account_id: Some(emergency.id),
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id,
            posted_on: "2026-04-04".into(),
            payee: "Save".into(),
            amount_cents: 5_000,
            kind: "transfer".into(),
            category_id: None,
            counterparty_account_id: Some(vacation.id),
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        let savings = db
            .summary("2026-04")
            .unwrap()
            .rules
            .into_iter()
            .find(|rule| rule.name == "Savings")
            .unwrap();
        assert!(savings.checked);
        assert_eq!(savings.actual_cents, 15_000);
        assert!(!savings.met);
        assert_eq!(savings.planned_cents, 20_000);
    }

    #[test]
    fn net_worth_by_month_applies_transactions_through_each_month() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 100_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id,
            posted_on: "2026-11-15".into(),
            payee: "Rent".into(),
            amount_cents: 10_000,
            kind: "expense".into(),
            category_id: None,
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        let series = db.net_worth_by_month().unwrap();
        let november = series.iter().find(|row| row.period == "2026-11").unwrap();
        assert_eq!(november.amount_cents, 90_000);
        let latest = series.last().unwrap();
        assert_eq!(latest.amount_cents, 90_000);
    }

    #[test]
    fn recurring_rule_posts_monthly_expense_and_weekly_savings_transfer() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let savings = db
            .create_account(NewAccount {
                name: "Savings".into(),
                kind: "savings".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        db.create_recurring(NewRecurring {
            payee: "Spotify".into(),
            account_id: checking.id.clone(),
            category_id: None,
            amount_cents: 1_099,
            kind: "expense".into(),
            cadence: "monthly".into(),
            day_of_month: None,
            next_on: "2026-12-01".into(),
            counterparty_account_id: None,
        })
        .unwrap();
        db.create_recurring(NewRecurring {
            payee: "Move to savings".into(),
            account_id: checking.id.clone(),
            category_id: None,
            amount_cents: 3_500,
            kind: "transfer".into(),
            cadence: "weekly".into(),
            day_of_month: None,
            next_on: "2026-12-01".into(),
            counterparty_account_id: Some(savings.id.clone()),
        })
        .unwrap();
        db.apply_due_recurring_on("2026-12-15").unwrap();
        db.apply_due_recurring_on("2026-12-15").unwrap();
        let txs = db.list_transactions(Some("2026-12"), None).unwrap();
        let spotify: Vec<_> = txs.iter().filter(|tx| tx.payee == "Spotify").collect();
        assert_eq!(spotify.len(), 1);
        assert_eq!(spotify[0].amount_cents, 1_099);
        assert_eq!(spotify[0].posted_on, "2026-12-01");
        let moves: Vec<_> = txs.iter().filter(|tx| tx.payee == "Move to savings").collect();
        assert_eq!(moves.len(), 3);
        assert!(moves.iter().all(|tx| tx.kind == "transfer"));
        assert!(moves
            .iter()
            .all(|tx| tx.counterparty_account_id.as_deref() == Some(savings.id.as_str())));
        let rules = db.list_recurring().unwrap();
        let spotify_rule = rules.iter().find(|rule| rule.payee == "Spotify").unwrap();
        assert_eq!(spotify_rule.next_on, "2027-01-01");
        let savings_rule = rules.iter().find(|rule| rule.payee == "Move to savings").unwrap();
        assert_eq!(savings_rule.next_on, "2026-12-22");

        db.create_recurring(NewRecurring {
            payee: "Coffee".into(),
            account_id: checking.id.clone(),
            category_id: None,
            amount_cents: 450,
            kind: "expense".into(),
            cadence: "daily".into(),
            day_of_month: None,
            next_on: "2026-12-14".into(),
            counterparty_account_id: None,
        })
        .unwrap();
        db.apply_due_recurring_on("2026-12-15").unwrap();
        let coffee: Vec<_> = db
            .list_transactions(Some("2026-12"), None)
            .unwrap()
            .into_iter()
            .filter(|tx| tx.payee == "Coffee")
            .collect();
        assert_eq!(coffee.len(), 2);
        assert_eq!(coffee[0].posted_on, "2026-12-15");
        assert_eq!(coffee[1].posted_on, "2026-12-14");
        let coffee_rule = db
            .list_recurring()
            .unwrap()
            .into_iter()
            .find(|rule| rule.payee == "Coffee")
            .unwrap();
        assert_eq!(coffee_rule.next_on, "2026-12-16");
    }

    #[test]
    fn updating_a_recurring_rule_rewrites_posts_from_a_past_date() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let rule = db
            .create_recurring(NewRecurring {
                payee: "Spotify".into(),
                account_id: checking.id.clone(),
                category_id: None,
                amount_cents: 1_099,
                kind: "expense".into(),
                cadence: "monthly".into(),
                day_of_month: None,
                next_on: "2026-11-01".into(),
                counterparty_account_id: None,
            })
            .unwrap();
        db.apply_due_recurring_on("2026-12-01").unwrap();
        db.update_recurring(
            &rule.id,
            NewRecurring {
                payee: "Spotify".into(),
                account_id: checking.id.clone(),
                category_id: None,
                amount_cents: 1_299,
                kind: "expense".into(),
                cadence: "monthly".into(),
                day_of_month: None,
                next_on: "2027-01-01".into(),
                counterparty_account_id: None,
            },
            Some("2026-11-01".into()),
        )
        .unwrap();
        let txs = db.list_transactions(None, None).unwrap();
        let spotify: Vec<_> = txs.iter().filter(|tx| tx.payee == "Spotify").collect();
        assert_eq!(spotify.len(), 2);
        assert!(spotify.iter().all(|tx| tx.amount_cents == 1_299));
        db.update_recurring(
            &rule.id,
            NewRecurring {
                payee: "Spotify".into(),
                account_id: checking.id.clone(),
                category_id: None,
                amount_cents: 1_499,
                kind: "expense".into(),
                cadence: "monthly".into(),
                day_of_month: None,
                next_on: "2027-01-01".into(),
                counterparty_account_id: None,
            },
            Some(today_iso()),
        )
        .unwrap();
        let later = db.list_transactions(None, None).unwrap();
        assert!(later.iter().filter(|tx| tx.payee == "Spotify").all(|tx| tx.amount_cents == 1_299));
        db.set_recurring_active(&rule.id, false).unwrap();
        db.delete_recurring(&rule.id).unwrap();
        assert!(db.list_recurring().unwrap().is_empty());
        assert_eq!(
            db.list_transactions(None, None)
                .unwrap()
                .iter()
                .filter(|tx| tx.payee == "Spotify")
                .count(),
            2
        );
    }

    #[test]
    fn november_seed_is_idempotent_and_fills_hybrid() {
        let db = temp_db();
        assert_eq!(db.seed_november_2026().unwrap(), 16);
        assert_eq!(db.seed_november_2026().unwrap(), 0);
        assert_eq!(
            db.settings().unwrap().budget_type.as_deref(),
            Some("fifty_thirty_twenty_envelope")
        );
        let november = db.list_transactions(Some("2026-11"), None).unwrap();
        assert_eq!(november.len(), 16);
        assert_eq!(
            november.iter().filter(|tx| tx.kind == "income").count(),
            2
        );
        assert_eq!(
            november.iter().filter(|tx| tx.kind == "transfer").count(),
            4
        );
        let summary = db.summary("2026-11").unwrap();
        assert_eq!(summary.income_cents, 800_000);
        assert!(summary.envelopes.iter().any(|line| line.name == "Rent"));
    }

    #[test]
    fn daily_backup_writes_once_and_now_overwrites() {
        let db = temp_db();
        assert!(db.maybe_daily_backup().unwrap());
        let today = today_iso();
        let path = db.dated_backup_path(&today).unwrap();
        assert!(path.exists());
        assert_eq!(db.settings().unwrap().last_backup_on.as_deref(), Some(today.as_str()));
        let first_len = std::fs::metadata(&path).unwrap().len();
        assert!(!db.maybe_daily_backup().unwrap());
        assert_eq!(std::fs::metadata(&path).unwrap().len(), first_len);
        db.create_account(NewAccount {
            name: "Checking".into(),
            kind: "checking".into(),
            opening_balance_cents: 0,
            external_id: None,
            credit_limit_cents: None,
            category_id: None,
            crypto_amount: None,
        })
        .unwrap();
        db.backup_now().unwrap();
        assert!(path.exists());
        assert_eq!(db.settings().unwrap().last_backup_on.as_deref(), Some(today.as_str()));
        assert!(std::fs::metadata(&path).unwrap().len() >= first_len);
    }

    #[test]
    fn restore_replaces_live_file_with_a_copy() {
        let mut db = temp_db();
        db.create_account(NewAccount {
            name: "Keep".into(),
            kind: "checking".into(),
            opening_balance_cents: 100,
            external_id: None,
            credit_limit_cents: None,
            category_id: None,
            crypto_amount: None,
        })
        .unwrap();
        db.backup_now().unwrap();
        let today = today_iso();
        db.create_account(NewAccount {
            name: "Later".into(),
            kind: "savings".into(),
            opening_balance_cents: 50,
            external_id: None,
            credit_limit_cents: None,
            category_id: None,
            crypto_amount: None,
        })
        .unwrap();
        assert_eq!(db.list_accounts().unwrap().len(), 2);
        db.restore(&today).unwrap();
        let names: Vec<_> = db.list_accounts().unwrap().into_iter().map(|account| account.name).collect();
        assert_eq!(names, vec!["Keep"]);
        let backups = db.list_backups().unwrap();
        assert!(backups.iter().any(|entry| entry.id == BEFORE_RESTORE_ID));
        db.restore(BEFORE_RESTORE_ID).unwrap();
        let names: Vec<_> = db.list_accounts().unwrap().into_iter().map(|account| account.name).collect();
        assert!(names.contains(&"Later".to_string()));
        assert!(names.contains(&"Keep".to_string()));
    }

    #[test]
    fn loan_payment_expense_counts_in_category_not_the_loan() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 200_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let needs = db
            .create_category(NewCategory {
                name: "Needs".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.insert_rule(&needs.id, "spending", Some(5000), None).unwrap();
        let mortgage = db
            .create_category(NewCategory {
                name: "Mortgage".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.update_category(
            &mortgage.id,
            &CategoryUpdate {
                name: None,
                budget_category_id: Some(Some(needs.id.clone())),
                hidden: None,
                carry_over: None,
            },
        )
        .unwrap();
        let loan = db
            .create_account(NewAccount {
                name: "Mortgage loan".into(),
                kind: "loan".into(),
                opening_balance_cents: 500_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: Some(mortgage.id.clone()),
                crypto_amount: None,
            })
            .unwrap();
        db.set_budget("2026-12", &[(mortgage.id.clone(), 200_000)])
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id.clone(),
            posted_on: "2026-12-08".into(),
            payee: "Lender".into(),
            amount_cents: 150_000,
            kind: "expense".into(),
            category_id: Some(mortgage.id.clone()),
            counterparty_account_id: Some(loan.id.clone()),
            note: String::new(),
            external_id: None,
            require_category: true,
            splits: Vec::new(),
        })
        .unwrap();
        let lines = db.budget("2026-12").unwrap();
        let line = lines
            .iter()
            .find(|line| line.category_id == mortgage.id)
            .unwrap();
        assert_eq!(line.actual_cents, 150_000);
        let balances = db.balances().unwrap();
        let checking_balance = balances
            .iter()
            .find(|(account, _)| account.id == checking.id)
            .unwrap()
            .1;
        let loan_balance = balances
            .iter()
            .find(|(account, _)| account.id == loan.id)
            .unwrap()
            .1;
        assert_eq!(checking_balance, 50_000);
        assert_eq!(loan_balance, 500_000);
    }

    #[test]
    fn expense_without_a_loan_dest_is_unchanged() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 10_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let groceries = db
            .create_category(NewCategory {
                name: "Groceries".into(),
                kind: "expense".into(),
            })
            .unwrap();
        db.set_budget("2026-12", &[(groceries.id.clone(), 10_000)])
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id.clone(),
            posted_on: "2026-12-08".into(),
            payee: "Market".into(),
            amount_cents: 2_000,
            kind: "expense".into(),
            category_id: Some(groceries.id.clone()),
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: true,
            splits: Vec::new(),
        })
        .unwrap();
        assert_eq!(db.balances().unwrap()[0].1, 8_000);
        let lines = db.budget("2026-12").unwrap();
        let line = lines
            .iter()
            .find(|line| line.category_id == groceries.id)
            .unwrap();
        assert_eq!(line.actual_cents, 2_000);
    }

    #[test]
    fn expense_cannot_dest_a_credit_card() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 10_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let card = db
            .create_account(NewAccount {
                name: "Visa".into(),
                kind: "credit".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let groceries = db
            .create_category(NewCategory {
                name: "Groceries".into(),
                kind: "expense".into(),
            })
            .unwrap();
        let tx = db
            .create_transaction(NewTransaction {
                account_id: checking.id,
                posted_on: "2026-12-08".into(),
                payee: "Card payment".into(),
                amount_cents: 2_000,
                kind: "expense".into(),
                category_id: Some(groceries.id),
                counterparty_account_id: Some(card.id.clone()),
                note: String::new(),
                external_id: None,
                require_category: true,
                splits: Vec::new(),
            })
            .unwrap();
        assert!(tx.counterparty_account_id.is_none());
        let card_balance = db
            .balances()
            .unwrap()
            .into_iter()
            .find(|(account, _)| account.id == card.id)
            .unwrap()
            .1;
        assert_eq!(card_balance, 0);
    }

    #[test]
    fn only_a_loan_can_link_to_a_category() {
        let db = temp_db();
        let groceries = db
            .create_category(NewCategory {
                name: "Groceries".into(),
                kind: "expense".into(),
            })
            .unwrap();
        let err = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: Some(groceries.id.clone()),
                crypto_amount: None,
            })
            .unwrap_err();
        assert!(err.to_string().contains("loan"));
        let card = db
            .create_account(NewAccount {
                name: "Visa".into(),
                kind: "credit".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let err = db
            .update_account(
                &card.id,
                None,
                None,
                None,
                None,
                None,
                Some(Some(groceries.id)),
                None,
            )
            .unwrap_err();
        assert!(err.to_string().contains("loan"));
    }

    #[test]
    fn crypto_account_holds_amount_and_counts_as_savings() {
        let db = temp_db();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 1_000_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let bitcoin = db
            .create_account(NewAccount {
                name: "Bitcoin".into(),
                kind: "crypto".into(),
                opening_balance_cents: 1_000_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: Some("0.2".into()),
            })
            .unwrap();
        assert_eq!(bitcoin.crypto_amount.as_deref(), Some("0.2"));
        assert!(db.has_savings_destination().unwrap());
        db.create_transaction(NewTransaction {
            account_id: checking.id,
            posted_on: "2026-12-08".into(),
            payee: "Buy Bitcoin".into(),
            amount_cents: 1_000_000,
            kind: "transfer".into(),
            category_id: None,
            counterparty_account_id: Some(bitcoin.id.clone()),
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        assert_eq!(db.savings_transfer_actual("2026-12-01", "2027-01-01").unwrap(), 1_000_000);
        let balances = db.balances().unwrap();
        let crypto_balance = balances
            .iter()
            .find(|(account, _)| account.id == bitcoin.id)
            .unwrap();
        assert_eq!(crypto_balance.1, 2_000_000);
        assert_eq!(crypto_balance.0.crypto_amount.as_deref(), Some("0.2"));
    }

    #[test]
    fn changing_a_debt_balance_is_not_blocked_by_a_negative_opening() {
        let db = temp_db();
        let card = db
            .create_account(NewAccount {
                name: "Visa".into(),
                kind: "credit".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: card.id.clone(),
            posted_on: "2026-12-08".into(),
            payee: "Store".into(),
            amount_cents: 5_000,
            kind: "expense".into(),
            category_id: None,
            counterparty_account_id: None,
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        assert_eq!(db.balances().unwrap()[0].1, 5_000);
        db.update_account(
            &card.id,
            None,
            Some(-4_000),
            None,
            None,
            None,
            None,
            None,
        )
        .unwrap();
        assert_eq!(db.balances().unwrap()[0].1, 1_000);
    }

    #[test]
    fn savings_subcategory_counts_tagged_transfers() {
        let db = temp_db();
        db.update_settings(&SettingsUpdate {
            budget_type: Some("fifty_thirty_twenty_envelope".into()),
            ..SettingsUpdate::default()
        })
        .unwrap();
        let savings = db.category_by_name("Savings").unwrap().unwrap();
        let bitcoin = db
            .ensure_nested_expense("bitcoin", &savings.id)
            .unwrap();
        db.set_budget("2026-12", &[(bitcoin.clone(), 50_000)]).unwrap();
        let checking = db
            .create_account(NewAccount {
                name: "Checking".into(),
                kind: "checking".into(),
                opening_balance_cents: 200_000,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: None,
            })
            .unwrap();
        let crypto = db
            .create_account(NewAccount {
                name: "Bitcoin".into(),
                kind: "crypto".into(),
                opening_balance_cents: 0,
                external_id: None,
                credit_limit_cents: None,
                category_id: None,
                crypto_amount: Some("0.2".into()),
            })
            .unwrap();
        db.create_transaction(NewTransaction {
            account_id: checking.id,
            posted_on: "2026-12-08".into(),
            payee: "Buy Bitcoin".into(),
            amount_cents: 10_000,
            kind: "transfer".into(),
            category_id: Some(bitcoin.clone()),
            counterparty_account_id: Some(crypto.id),
            note: String::new(),
            external_id: None,
            require_category: false,
            splits: Vec::new(),
        })
        .unwrap();
        let summary = db.summary("2026-12").unwrap();
        let savings_rule = summary
            .rules
            .iter()
            .find(|rule| rule.name == "Savings")
            .unwrap();
        assert_eq!(savings_rule.actual_cents, 10_000);
        let envelope = summary
            .envelopes
            .iter()
            .find(|line| line.category_id == bitcoin)
            .unwrap();
        assert_eq!(envelope.actual_cents, 10_000);
    }
}
