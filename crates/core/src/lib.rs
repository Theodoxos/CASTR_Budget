use thiserror::Error;
use time::{Date, Duration, Month, OffsetDateTime};

#[derive(Debug, Error, PartialEq, Eq)]
pub enum CoreError {
    #[error("{0}")]
    Message(String),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AccountKind {
    Checking,
    Savings,
    Cash,
    Credit,
    Loan,
    Crypto,
}

impl AccountKind {
    pub fn parse(value: &str) -> Result<Self, CoreError> {
        match value {
            "checking" => Ok(Self::Checking),
            "savings" => Ok(Self::Savings),
            "cash" => Ok(Self::Cash),
            "credit" => Ok(Self::Credit),
            "loan" => Ok(Self::Loan),
            "crypto" => Ok(Self::Crypto),
            other => Err(CoreError::Message(format!("unknown account kind {other}"))),
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Checking => "checking",
            Self::Savings => "savings",
            Self::Cash => "cash",
            Self::Credit => "credit",
            Self::Loan => "loan",
            Self::Crypto => "crypto",
        }
    }

    pub fn is_debt(self) -> bool {
        matches!(self, Self::Credit | Self::Loan)
    }

    pub fn is_savings_like(self) -> bool {
        matches!(self, Self::Savings | Self::Crypto)
    }

    /// Checking, savings, cash, or crypto — the funding side of a debt payment.
    pub fn is_funding_account(self) -> bool {
        matches!(self, Self::Checking | Self::Savings | Self::Cash | Self::Crypto)
    }

    /// Credit card or loan — the debt side of a debt payment.
    pub fn is_debt_account(self) -> bool {
        self.is_debt()
    }

    pub fn accepts_income(self) -> bool {
        matches!(self, Self::Checking | Self::Cash)
    }
}

/// Coin quantity for a crypto account. At most 18 decimal places, not negative.
pub fn parse_crypto_amount(value: &str) -> Result<String, CoreError> {
    let text = value.trim().replace(',', "");
    if text.is_empty() {
        return Err(CoreError::Message("enter how much crypto you hold".into()));
    }
    if text.starts_with('-') {
        return Err(CoreError::Message("crypto amount cannot be negative".into()));
    }
    let digits = text.strip_prefix('+').unwrap_or(&text);
    let parts: Vec<&str> = digits.split('.').collect();
    if parts.is_empty() || parts.len() > 2 {
        return Err(CoreError::Message("crypto amount must be a number".into()));
    }
    let whole_raw = parts[0];
    if !whole_raw.is_empty() && !whole_raw.bytes().all(|b| b.is_ascii_digit()) {
        return Err(CoreError::Message("crypto amount must be a number".into()));
    }
    if parts.len() == 2 {
        if parts[1].is_empty() || parts[1].len() > 18 || !parts[1].bytes().all(|b| b.is_ascii_digit()) {
            return Err(CoreError::Message(
                "crypto amount can have at most 18 decimal places".into(),
            ));
        }
    } else if whole_raw.is_empty() {
        return Err(CoreError::Message("crypto amount must be a number".into()));
    }
    let whole = if whole_raw.is_empty() || whole_raw.chars().all(|ch| ch == '0') {
        "0"
    } else {
        whole_raw.trim_start_matches('0')
    };
    Ok(if parts.len() == 2 {
        format!("{whole}.{}", parts[1])
    } else {
        whole.to_string()
    })
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CategoryKind {
    Income,
    Expense,
}

impl CategoryKind {
    pub fn parse(value: &str) -> Result<Self, CoreError> {
        match value {
            "income" => Ok(Self::Income),
            "expense" => Ok(Self::Expense),
            other => Err(CoreError::Message(format!("unknown category kind {other}"))),
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Income => "income",
            Self::Expense => "expense",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TxKind {
    Income,
    Expense,
    Transfer,
    DebtPayment,
    Ignore,
}

impl TxKind {
    pub fn parse(value: &str) -> Result<Self, CoreError> {
        match value {
            "income" => Ok(Self::Income),
            "expense" => Ok(Self::Expense),
            "transfer" => Ok(Self::Transfer),
            "debt_payment" => Ok(Self::DebtPayment),
            "ignore" => Ok(Self::Ignore),
            other => Err(CoreError::Message(format!("unknown transaction kind {other}"))),
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Income => "income",
            Self::Expense => "expense",
            Self::Transfer => "transfer",
            Self::DebtPayment => "debt_payment",
            Self::Ignore => "ignore",
        }
    }
}

/// Fold bank junk so `STARBUCKS #123` and `Starbucks` share a rule key.
pub fn normalize_payee(name: &str) -> String {
    let collapsed = name.split_whitespace().collect::<Vec<_>>().join(" ");
    let lower = collapsed.to_lowercase();
    let mut tokens: Vec<&str> = lower.split_whitespace().collect();
    while tokens.last().is_some_and(|token| is_store_number_token(token)) {
        tokens.pop();
    }
    tokens.join(" ")
}

fn is_store_number_token(token: &str) -> bool {
    let trimmed = token.trim_matches(|c: char| matches!(c, '#' | '*' | '-' | '.' | ','));
    if trimmed.is_empty() {
        return true;
    }
    if let Some(rest) = token.strip_prefix('#') {
        return !rest.is_empty() && rest.chars().all(|c| c.is_ascii_digit());
    }
    trimmed.chars().all(|c| c.is_ascii_digit())
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Cadence {
    Daily,
    Weekly,
    Monthly,
}

impl Cadence {
    pub fn parse(value: &str) -> Result<Self, CoreError> {
        match value {
            "daily" => Ok(Self::Daily),
            "weekly" => Ok(Self::Weekly),
            "monthly" => Ok(Self::Monthly),
            other => Err(CoreError::Message(format!("unknown cadence {other}"))),
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Daily => "daily",
            Self::Weekly => "weekly",
            Self::Monthly => "monthly",
        }
    }
}

fn iso_date(value: &str) -> Result<Date, CoreError> {
    let parts: Vec<_> = value.split('-').collect();
    if parts.len() != 3 {
        return Err(CoreError::Message("date must be YYYY-MM-DD".into()));
    }
    let year: i32 = parts[0]
        .parse()
        .map_err(|_| CoreError::Message("date must be YYYY-MM-DD".into()))?;
    let month: u8 = parts[1]
        .parse()
        .map_err(|_| CoreError::Message("date must be YYYY-MM-DD".into()))?;
    let day: u8 = parts[2]
        .parse()
        .map_err(|_| CoreError::Message("date must be YYYY-MM-DD".into()))?;
    if parts[0].len() != 4 || parts[1].len() != 2 || parts[2].len() != 2 {
        return Err(CoreError::Message("date must be YYYY-MM-DD".into()));
    }
    let month = Month::try_from(month).map_err(|_| CoreError::Message("date must be YYYY-MM-DD".into()))?;
    Date::from_calendar_date(year, month, day).map_err(|_| CoreError::Message("date must be YYYY-MM-DD".into()))
}

pub fn parse_iso_date(value: &str) -> Result<(), CoreError> {
    iso_date(value).map(|_| ())
}

pub fn format_iso_date(date: Date) -> String {
    format!(
        "{:04}-{:02}-{:02}",
        date.year(),
        u8::from(date.month()),
        date.day()
    )
}

pub fn today_iso() -> String {
    format_iso_date(OffsetDateTime::now_utc().date())
}

pub fn advance_recurring_on(
    date: &str,
    cadence: Cadence,
    day_of_month: Option<i64>,
) -> Result<String, CoreError> {
    let start = iso_date(date)?;
    match cadence {
        Cadence::Daily => Ok(format_iso_date(start.saturating_add(Duration::days(1)))),
        Cadence::Weekly => Ok(format_iso_date(start.saturating_add(Duration::days(7)))),
        Cadence::Monthly => {
            let month_num = u8::from(start.month());
            let (year, month) = if month_num == 12 {
                (start.year() + 1, 1u8)
            } else {
                (start.year(), month_num + 1)
            };
            let month = Month::try_from(month)
                .map_err(|_| CoreError::Message("date must be YYYY-MM-DD".into()))?;
            let preferred = day_of_month
                .and_then(|day| u8::try_from(day).ok())
                .filter(|day| *day >= 1)
                .unwrap_or(start.day());
            let mut day = preferred;
            while day >= 1 {
                if let Ok(next) = Date::from_calendar_date(year, month, day) {
                    return Ok(format_iso_date(next));
                }
                day -= 1;
            }
            Err(CoreError::Message("date must be YYYY-MM-DD".into()))
        }
    }
}

pub fn parse_period(value: &str) -> Result<(), CoreError> {
    let parts: Vec<_> = value.split('-').collect();
    if parts.len() != 2 || parts[0].len() != 4 || parts[1].len() != 2 {
        return Err(CoreError::Message("period must be YYYY-MM".into()));
    }
    let year: i32 = parts[0]
        .parse()
        .map_err(|_| CoreError::Message("period must be YYYY-MM".into()))?;
    let month: u8 = parts[1]
        .parse()
        .map_err(|_| CoreError::Message("period must be YYYY-MM".into()))?;
    let month = Month::try_from(month).map_err(|_| CoreError::Message("period must be YYYY-MM".into()))?;
    time::Date::from_calendar_date(year, month, 1)
        .map_err(|_| CoreError::Message("period must be YYYY-MM".into()))?;
    Ok(())
}

pub fn period_bounds(period: &str) -> Result<(String, String), CoreError> {
    parse_period(period)?;
    let year: i32 = period[0..4].parse().unwrap();
    let month: u8 = period[5..7].parse().unwrap();
    let start = format!("{year:04}-{month:02}-01");
    let (next_year, next_month) = if month == 12 {
        (year + 1, 1)
    } else {
        (year, month + 1)
    };
    let end = format!("{next_year:04}-{next_month:02}-01");
    Ok((start, end))
}

pub fn current_period() -> String {
    let now = OffsetDateTime::now_utc();
    format!("{:04}-{:02}", now.year(), u8::from(now.month()))
}

pub fn unix_to_date(secs: i64) -> Result<String, CoreError> {
    let dt = OffsetDateTime::from_unix_timestamp(secs)
        .map_err(|_| CoreError::Message("invalid timestamp".into()))?;
    Ok(format!(
        "{:04}-{:02}-{:02}",
        dt.year(),
        u8::from(dt.month()),
        dt.day()
    ))
}

pub fn parse_currency(value: &str) -> Result<String, CoreError> {
    if value.len() == 3 && value.chars().all(|c| c.is_ascii_uppercase()) {
        Ok(value.to_string())
    } else {
        Err(CoreError::Message(
            "currency must be a 3-letter ISO code".into(),
        ))
    }
}

/// Parse a decimal money string into minor units. At most two fraction digits.
pub fn parse_decimal_to_cents(value: &str) -> Result<i64, CoreError> {
    let text = value.trim();
    if text.is_empty() {
        return Err(CoreError::Message("amount is empty".into()));
    }
    let (negative, digits) = if let Some(rest) = text.strip_prefix('-') {
        (true, rest)
    } else if let Some(rest) = text.strip_prefix('+') {
        (false, rest)
    } else {
        (false, text)
    };
    if digits.is_empty() || !digits.chars().all(|c| c.is_ascii_digit() || c == '.') {
        return Err(CoreError::Message(format!("invalid amount {value}")));
    }
    let (whole, frac) = match digits.split_once('.') {
        Some((whole, frac)) => {
            if frac.len() > 2 || frac.is_empty() && digits.ends_with('.') {
                return Err(CoreError::Message(format!("invalid amount {value}")));
            }
            (whole, frac)
        }
        None => (digits, ""),
    };
    if whole.is_empty() || !whole.chars().all(|c| c.is_ascii_digit()) {
        return Err(CoreError::Message(format!("invalid amount {value}")));
    }
    if !frac.chars().all(|c| c.is_ascii_digit()) {
        return Err(CoreError::Message(format!("invalid amount {value}")));
    }
    let frac_padded = format!("{frac:0<2}");
    let combined = format!("{whole}{frac_padded}");
    let cents: i64 = combined
        .parse()
        .map_err(|_| CoreError::Message(format!("invalid amount {value}")))?;
    Ok(if negative { -cents } else { cents })
}

pub fn format_cents(cents: i64) -> String {
    let negative = cents < 0;
    let abs = cents.unsigned_abs();
    let body = format!("{}.{:02}", abs / 100, abs % 100);
    if negative {
        format!("-{body}")
    } else {
        body
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TxEffect {
    pub account_id: String,
    pub counterparty_account_id: Option<String>,
    pub kind: TxKind,
    pub amount_cents: i64,
}

pub fn signed_effect(viewer_id: &str, viewer_kind: AccountKind, tx: &TxEffect) -> i64 {
    let is_source = tx.account_id == viewer_id;
    let is_dest = tx.counterparty_account_id.as_deref() == Some(viewer_id);
    if !is_source && !is_dest {
        return 0;
    }
    let debt = viewer_kind.is_debt();
    match tx.kind {
        TxKind::Income if is_source => {
            if debt {
                -tx.amount_cents
            } else {
                tx.amount_cents
            }
        }
        TxKind::Ignore => 0,
        TxKind::Expense if is_source => {
            if debt {
                tx.amount_cents
            } else {
                -tx.amount_cents
            }
        }
        TxKind::Expense if is_dest => 0,
        TxKind::Transfer if is_source => {
            if debt {
                tx.amount_cents
            } else {
                -tx.amount_cents
            }
        }
        TxKind::Transfer if is_dest => {
            if debt {
                -tx.amount_cents
            } else {
                tx.amount_cents
            }
        }
        TxKind::DebtPayment if is_source => -tx.amount_cents,
        TxKind::DebtPayment if is_dest => {
            if debt {
                -tx.amount_cents
            } else {
                tx.amount_cents
            }
        }
        _ => 0,
    }
}

pub fn account_balance(opening_balance_cents: i64, viewer_id: &str, viewer_kind: AccountKind, txs: &[TxEffect]) -> i64 {
    txs.iter().fold(opening_balance_cents, |total, tx| {
        total + signed_effect(viewer_id, viewer_kind, tx)
    })
}

#[derive(Clone, Debug)]
pub struct TxDraft {
    pub kind: TxKind,
    pub amount_cents: i64,
    pub source_kind: AccountKind,
    pub dest_kind: Option<AccountKind>,
    pub category_kind: Option<CategoryKind>,
    pub require_category: bool,
}

pub fn validate_transaction(draft: &TxDraft) -> Result<(), CoreError> {
    if draft.amount_cents <= 0 {
        return Err(CoreError::Message("amount must be greater than zero".into()));
    }
    match draft.kind {
        TxKind::Expense => {
            if draft.require_category && draft.category_kind != Some(CategoryKind::Expense) {
                return Err(CoreError::Message(
                    "an expense needs an expense category".into(),
                ));
            }
            if draft.category_kind == Some(CategoryKind::Income) {
                return Err(CoreError::Message(
                    "an expense cannot use an income category".into(),
                ));
            }
            if draft.dest_kind.is_some() {
                return Err(CoreError::Message(
                    "an expense is recorded on one account".into(),
                ));
            }
        }
        TxKind::Income => {
            if !draft.source_kind.accepts_income() {
                return Err(CoreError::Message(
                    "income can only be added to a checking or cash account".into(),
                ));
            }
            if draft.dest_kind.is_some() {
                return Err(CoreError::Message("income is recorded on one account".into()));
            }
            if draft.category_kind == Some(CategoryKind::Expense) {
                return Err(CoreError::Message(
                    "income cannot use an expense category".into(),
                ));
            }
        }
        TxKind::Transfer => {
            let dest = draft.dest_kind.ok_or_else(|| {
                CoreError::Message("a transfer needs a destination account".into())
            })?;
            if draft.source_kind.is_debt() || dest.is_debt() {
                return Err(CoreError::Message(
                    "transfers stay between asset accounts; use a debt payment to pay a card or loan"
                        .into(),
                ));
            }
            match draft.category_kind {
                None => {}
                Some(CategoryKind::Expense) => {
                    if !dest.is_savings_like() {
                        return Err(CoreError::Message(
                            "a savings category is only for transfers into savings or crypto".into(),
                        ));
                    }
                }
                Some(_) => {
                    return Err(CoreError::Message(
                        "a transfer can only use a savings category".into(),
                    ));
                }
            }
        }
        TxKind::DebtPayment => {
            let debt = draft.dest_kind.ok_or_else(|| {
                CoreError::Message("a debt payment needs a debt account".into())
            })?;
            if !draft.source_kind.is_funding_account() {
                return Err(CoreError::Message(
                    "the funding account must be checking, savings, or cash".into(),
                ));
            }
            if !debt.is_debt_account() {
                return Err(CoreError::Message(
                    "the debt account must be a credit card or loan".into(),
                ));
            }
            if draft.category_kind.is_some() {
                return Err(CoreError::Message(
                    "a debt payment has no category; the purchase was already spending".into(),
                ));
            }
        }
        TxKind::Ignore => {
            if draft.dest_kind.is_some() {
                return Err(CoreError::Message("an ignored transaction is recorded on one account".into()));
            }
            if draft.category_kind.is_some() {
                return Err(CoreError::Message("an ignored transaction has no category".into()));
            }
        }
    }
    Ok(())
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Weekday {
    Mon,
    Tue,
    Wed,
    Thu,
    Fri,
    Sat,
    Sun,
}

impl Weekday {
    pub fn parse(value: &str) -> Result<Self, CoreError> {
        match value {
            "mon" => Ok(Self::Mon),
            "tue" => Ok(Self::Tue),
            "wed" => Ok(Self::Wed),
            "thu" => Ok(Self::Thu),
            "fri" => Ok(Self::Fri),
            "sat" => Ok(Self::Sat),
            "sun" => Ok(Self::Sun),
            other => Err(CoreError::Message(format!("unknown weekday {other}"))),
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Mon => "mon",
            Self::Tue => "tue",
            Self::Wed => "wed",
            Self::Thu => "thu",
            Self::Fri => "fri",
            Self::Sat => "sat",
            Self::Sun => "sun",
        }
    }

    fn time_weekday(self) -> time::Weekday {
        match self {
            Self::Mon => time::Weekday::Monday,
            Self::Tue => time::Weekday::Tuesday,
            Self::Wed => time::Weekday::Wednesday,
            Self::Thu => time::Weekday::Thursday,
            Self::Fri => time::Weekday::Friday,
            Self::Sat => time::Weekday::Saturday,
            Self::Sun => time::Weekday::Sunday,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct NetWorth {
    pub assets_cents: i64,
    pub liabilities_cents: i64,
    pub net_cents: i64,
}

pub fn net_worth(accounts: &[(AccountKind, i64)]) -> NetWorth {
    let mut assets_cents = 0;
    let mut liabilities_cents = 0;
    for (kind, balance) in accounts {
        if kind.is_debt() {
            liabilities_cents += *balance;
        } else {
            assets_cents += *balance;
        }
    }
    NetWorth {
        assets_cents,
        liabilities_cents,
        net_cents: assets_cents - liabilities_cents,
    }
}

pub fn nearest_percent(income_cents: i64, percent_bps: i64) -> i64 {
    let product = income_cents as i128 * percent_bps as i128;
    let divisor = 10_000i128;
    let rounded = if product >= 0 {
        (product + divisor / 2) / divisor
    } else {
        (product - divisor / 2) / divisor
    };
    rounded as i64
}

/// Monthly cents for a percentage plan that must total the month's income.
/// Each share except the last is rounded to the nearest cent. The last share
/// absorbs the leftover so the shares add up to `income_cents`.
pub fn allocate_percentages(income_cents: i64, percent_bps: &[i64]) -> Vec<i64> {
    if percent_bps.is_empty() {
        return Vec::new();
    }
    if income_cents == 0 {
        return vec![0; percent_bps.len()];
    }
    let mut amounts = Vec::with_capacity(percent_bps.len());
    let mut assigned = 0i64;
    for (index, bps) in percent_bps.iter().enumerate() {
        if index + 1 == percent_bps.len() {
            amounts.push(income_cents - assigned);
        } else {
            let share = nearest_percent(income_cents, *bps);
            assigned += share;
            amounts.push(share);
        }
    }
    amounts
}

pub fn daily_shares(planned_cents: i64, day_count: usize) -> Vec<i64> {
    if day_count == 0 {
        return Vec::new();
    }
    let days = day_count as i64;
    let base = planned_cents / days;
    let mut shares = vec![base; day_count];
    let remainder = planned_cents - base * days;
    if let Some(last) = shares.last_mut() {
        *last += remainder;
    }
    shares
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DatedShare {
    pub date: String,
    pub planned_cents: i64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct WeekShare {
    pub start: String,
    pub end: String,
    pub planned_cents: i64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MonthShares {
    pub days: Vec<DatedShare>,
    pub weeks: Vec<WeekShare>,
}

pub fn month_shares(
    period: &str,
    week_starts_on: Weekday,
    planned_cents: i64,
) -> Result<MonthShares, CoreError> {
    parse_period(period)?;
    let year: i32 = period[..4].parse().map_err(|_| CoreError::Message("invalid period".into()))?;
    let month_num: u8 = period[5..7].parse().map_err(|_| CoreError::Message("invalid period".into()))?;
    let month = Month::try_from(month_num).map_err(|_| CoreError::Message("invalid period".into()))?;
    let mut date = time::Date::from_calendar_date(year, month, 1)
        .map_err(|_| CoreError::Message("invalid period".into()))?;
    let count = month.length(year) as usize;
    let amounts = daily_shares(planned_cents, count);
    let mut built = Vec::with_capacity(count);
    for amount in amounts {
        built.push((date, amount));
        date = date
            .next_day()
            .ok_or_else(|| CoreError::Message("invalid period".into()))?;
    }
    let days = built
        .iter()
        .map(|(day, amount)| DatedShare {
            date: format_date(*day),
            planned_cents: *amount,
        })
        .collect();
    let start_on = week_starts_on.time_weekday();
    let mut weeks = Vec::new();
    let mut chunk: Vec<(time::Date, i64)> = Vec::new();
    for item in built {
        if !chunk.is_empty() && item.0.weekday() == start_on {
            weeks.push(week_from(&chunk));
            chunk.clear();
        }
        chunk.push(item);
    }
    if !chunk.is_empty() {
        weeks.push(week_from(&chunk));
    }
    Ok(MonthShares { days, weeks })
}

fn week_from(chunk: &[(time::Date, i64)]) -> WeekShare {
    let planned_cents = chunk.iter().map(|(_, amount)| *amount).sum();
    WeekShare {
        start: format_date(chunk[0].0),
        end: format_date(chunk[chunk.len() - 1].0),
        planned_cents,
    }
}

fn format_date(date: time::Date) -> String {
    format!(
        "{:04}-{:02}-{:02}",
        date.year(),
        u8::from(date.month()),
        date.day()
    )
}

pub fn carry_forward(carried_in: i64, assigned: i64, spent: i64, carry_over: bool) -> i64 {
    if !carry_over {
        return 0;
    }
    (carried_in + assigned - spent).max(0)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PlanRole {
    Spending,
    Savings,
    DebtPaydown,
}

impl PlanRole {
    pub fn parse(value: &str) -> Result<Self, CoreError> {
        match value {
            "spending" => Ok(Self::Spending),
            "savings" => Ok(Self::Savings),
            "debt_paydown" => Ok(Self::DebtPaydown),
            other => Err(CoreError::Message(format!("unknown plan role {other}"))),
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Spending => "spending",
            Self::Savings => "savings",
            Self::DebtPaydown => "debt_paydown",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RuleEvaluation {
    pub checked: bool,
    pub met: bool,
    pub difference_cents: i64,
}

pub fn evaluate_rule(
    role: PlanRole,
    planned_cents: i64,
    actual_cents: i64,
    marked_accounts: bool,
    income_cents: i64,
    percentage: bool,
) -> RuleEvaluation {
    let waiting_for_income = percentage && income_cents == 0;
    let checked = match role {
        PlanRole::Spending => !waiting_for_income,
        PlanRole::Savings | PlanRole::DebtPaydown => marked_accounts && !waiting_for_income,
    };
    if !checked {
        return RuleEvaluation {
            checked: false,
            met: false,
            difference_cents: 0,
        };
    }
    let met = match role {
        PlanRole::Spending => actual_cents <= planned_cents,
        PlanRole::Savings | PlanRole::DebtPaydown => actual_cents >= planned_cents,
    };
    RuleEvaluation {
        checked: true,
        met,
        difference_cents: if met {
            0
        } else {
            (actual_cents - planned_cents).abs()
        },
    }
}

pub fn months_inclusive(start: &str, end: &str) -> Result<Vec<String>, CoreError> {
    parse_period(start)?;
    parse_period(end)?;
    if start > end {
        return Err(CoreError::Message("the start month is after the end month".into()));
    }
    let mut months = Vec::new();
    let mut current = start.to_string();
    loop {
        months.push(current.clone());
        if current == end {
            break;
        }
        current = next_month(&current)?;
    }
    Ok(months)
}

pub fn next_month(period: &str) -> Result<String, CoreError> {
    parse_period(period)?;
    let year: i32 = period[..4].parse().map_err(|_| CoreError::Message("invalid period".into()))?;
    let month_num: u8 = period[5..7].parse().map_err(|_| CoreError::Message("invalid period".into()))?;
    if month_num == 12 {
        Ok(format!("{:04}-01", year + 1))
    } else {
        Ok(format!("{:04}-{:02}", year, month_num + 1))
    }
}

pub fn previous_month(period: &str) -> Result<String, CoreError> {
    parse_period(period)?;
    let year: i32 = period[..4].parse().map_err(|_| CoreError::Message("invalid period".into()))?;
    let month_num: u8 = period[5..7].parse().map_err(|_| CoreError::Message("invalid period".into()))?;
    if month_num == 1 {
        Ok(format!("{:04}-12", year - 1))
    } else {
        Ok(format!("{:04}-{:02}", year, month_num - 1))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tx(kind: TxKind, source: &str, dest: Option<&str>, amount: i64) -> TxEffect {
        TxEffect {
            account_id: source.into(),
            counterparty_account_id: dest.map(str::to_string),
            kind,
            amount_cents: amount,
        }
    }

    #[test]
    fn normalize_payee_strips_store_numbers() {
        assert_eq!(normalize_payee("STARBUCKS #1234"), normalize_payee("Starbucks"));
        assert_eq!(normalize_payee("  Starbucks   #123  "), "starbucks");
        assert_eq!(normalize_payee("PAYMENT THANK YOU"), "payment thank you");
    }

    #[test]
    fn parses_decimal_amounts() {
        assert_eq!(parse_decimal_to_cents("12.34").unwrap(), 1234);
        assert_eq!(parse_decimal_to_cents("-0.1").unwrap(), -10);
        assert_eq!(parse_decimal_to_cents("12").unwrap(), 1200);
        assert!(parse_decimal_to_cents("1.234").is_err());
    }

    #[test]
    fn formats_cents() {
        assert_eq!(format_cents(1234), "12.34");
        assert_eq!(format_cents(-50), "-0.50");
        assert_eq!(format_cents(0), "0.00");
    }

    #[test]
    fn asset_expense_and_income_change_cash() {
        let txs = [
            tx(TxKind::Income, "chk", None, 5000),
            tx(TxKind::Expense, "chk", None, 2500),
        ];
        let balance = account_balance(10000, "chk", AccountKind::Checking, &txs);
        assert_eq!(balance, 12500);
    }

    #[test]
    fn transfer_moves_between_assets() {
        let txs = [tx(TxKind::Transfer, "chk", Some("sav"), 1000)];
        assert_eq!(
            account_balance(5000, "chk", AccountKind::Checking, &txs),
            4000
        );
        assert_eq!(
            account_balance(0, "sav", AccountKind::Savings, &txs),
            1000
        );
    }

    #[test]
    fn expense_does_not_change_the_loan_balance() {
        let payment = tx(TxKind::Expense, "chk", Some("loan"), 2000);
        assert_eq!(
            account_balance(10000, "chk", AccountKind::Checking, &[payment.clone()]),
            8000
        );
        assert_eq!(
            account_balance(50000, "loan", AccountKind::Loan, &[payment]),
            50000
        );
    }

    #[test]
    fn ignore_does_not_change_the_account_balance() {
        let ignored = tx(TxKind::Ignore, "chk", None, 2000);
        assert_eq!(
            account_balance(10000, "chk", AccountKind::Checking, &[ignored.clone()]),
            10000
        );
        let on_card = tx(TxKind::Ignore, "card", None, 2000);
        assert_eq!(
            account_balance(5000, "card", AccountKind::Credit, &[on_card]),
            5000
        );
    }

    #[test]
    fn card_purchase_increases_debt_and_payment_reduces_both() {
        let purchase = tx(TxKind::Expense, "card", None, 1500);
        assert_eq!(
            account_balance(5000, "card", AccountKind::Credit, &[purchase.clone()]),
            6500
        );
        let payment = tx(TxKind::DebtPayment, "chk", Some("card"), 2000);
        assert_eq!(
            account_balance(10000, "chk", AccountKind::Checking, &[payment.clone()]),
            8000
        );
        assert_eq!(
            account_balance(6500, "card", AccountKind::Credit, &[payment]),
            4500
        );
    }

    #[test]
    fn december_period_rolls_the_year() {
        assert_eq!(
            period_bounds("2026-12").unwrap(),
            ("2026-12-01".into(), "2027-01-01".into())
        );
    }

    #[test]
    fn debt_payment_rules() {
        let ok = TxDraft {
            kind: TxKind::DebtPayment,
            amount_cents: 100,
            source_kind: AccountKind::Checking,
            dest_kind: Some(AccountKind::Loan),
            category_kind: None,
            require_category: true,
        };
        assert!(validate_transaction(&ok).is_ok());
        let savings_funding = TxDraft {
            source_kind: AccountKind::Savings,
            dest_kind: Some(AccountKind::Credit),
            ..ok.clone()
        };
        assert!(validate_transaction(&savings_funding).is_ok());
        let bad_debt = TxDraft {
            dest_kind: Some(AccountKind::Savings),
            ..ok.clone()
        };
        assert!(validate_transaction(&bad_debt).is_err());
        let bad_funding = TxDraft {
            source_kind: AccountKind::Credit,
            ..ok
        };
        assert!(validate_transaction(&bad_funding).is_err());
    }

    #[test]
    fn expense_has_no_destination() {
        let expense = TxDraft {
            kind: TxKind::Expense,
            amount_cents: 100,
            source_kind: AccountKind::Checking,
            dest_kind: None,
            category_kind: Some(CategoryKind::Expense),
            require_category: true,
        };
        assert!(validate_transaction(&expense).is_ok());
        assert!(validate_transaction(&TxDraft {
            dest_kind: Some(AccountKind::Loan),
            ..expense
        })
        .is_err());
    }

    #[test]
    fn transfer_into_savings_may_use_a_savings_category() {
        let transfer = TxDraft {
            kind: TxKind::Transfer,
            amount_cents: 100,
            source_kind: AccountKind::Checking,
            dest_kind: Some(AccountKind::Crypto),
            category_kind: Some(CategoryKind::Expense),
            require_category: false,
        };
        assert!(validate_transaction(&transfer).is_ok());
        assert!(validate_transaction(&TxDraft {
            dest_kind: Some(AccountKind::Checking),
            ..transfer
        })
        .is_err());
    }

    #[test]
    fn income_is_its_own_category() {
        let income = TxDraft {
            kind: TxKind::Income,
            amount_cents: 100,
            source_kind: AccountKind::Checking,
            dest_kind: None,
            category_kind: None,
            require_category: true,
        };
        assert!(validate_transaction(&income).is_ok());
        assert!(validate_transaction(&TxDraft {
            category_kind: Some(CategoryKind::Expense),
            ..income
        })
        .is_err());
    }

    #[test]
    fn income_only_on_checking_or_cash() {
        let checking = TxDraft {
            kind: TxKind::Income,
            amount_cents: 100,
            source_kind: AccountKind::Checking,
            dest_kind: None,
            category_kind: None,
            require_category: false,
        };
        assert!(validate_transaction(&checking).is_ok());
        assert!(validate_transaction(&TxDraft {
            source_kind: AccountKind::Cash,
            ..checking.clone()
        })
        .is_ok());
        assert!(validate_transaction(&TxDraft {
            source_kind: AccountKind::Savings,
            ..checking.clone()
        })
        .is_err());
        assert!(validate_transaction(&TxDraft {
            source_kind: AccountKind::Credit,
            ..checking
        })
        .is_err());
    }

    #[test]
    fn unix_epoch_date() {
        assert_eq!(unix_to_date(1704067200).unwrap(), "2024-01-01");
    }

    #[test]
    fn parse_crypto_amount_keeps_fraction() {
        assert_eq!(parse_crypto_amount("0.2").unwrap(), "0.2");
        assert_eq!(parse_crypto_amount(".23").unwrap(), "0.23");
        assert_eq!(parse_crypto_amount("10").unwrap(), "10");
        assert!(parse_crypto_amount("-1").is_err());
        assert!(parse_crypto_amount("").is_err());
        assert!(parse_crypto_amount(".").is_err());
    }

    #[test]
    fn net_worth_subtracts_liabilities_and_keeps_a_negative_asset() {
        let accounts = [
            (AccountKind::Checking, 10_000),
            (AccountKind::Savings, 2_500),
            (AccountKind::Credit, 4_000),
            (AccountKind::Cash, -500),
        ];
        let worth = net_worth(&accounts);
        assert_eq!(worth.assets_cents, 12_000);
        assert_eq!(worth.liabilities_cents, 4_000);
        assert_eq!(worth.net_cents, 8_000);
    }

    #[test]
    fn percentage_plan_uses_month_income_and_the_last_share_absorbs_cents() {
        assert_eq!(allocate_percentages(0, &[5000, 3000, 2000]), vec![0, 0, 0]);
        assert_eq!(
            allocate_percentages(100_000, &[5000, 3000, 2000]),
            vec![50_000, 30_000, 20_000]
        );
        let rounded = allocate_percentages(100, &[3333, 3333, 3334]);
        assert_eq!(rounded.iter().sum::<i64>(), 100);
        assert_eq!(rounded[2], 100 - rounded[0] - rounded[1]);
    }

    #[test]
    fn month_is_split_across_days_and_a_short_week_adds_those_days() {
        let shares = month_shares("2026-04", Weekday::Mon, 50_000).unwrap();
        assert_eq!(shares.days.len(), 30);
        assert_eq!(shares.days.iter().map(|day| day.planned_cents).sum::<i64>(), 50_000);
        assert!(shares.days.iter().all(|day| day.date.starts_with("2026-04-")));
        let short = shares.weeks.iter().find(|week| week.start == "2026-04-27").unwrap();
        let expected: i64 = shares
            .days
            .iter()
            .filter(|day| day.date.as_str() >= "2026-04-27")
            .map(|day| day.planned_cents)
            .sum();
        assert_eq!(short.planned_cents, expected);
        assert_eq!(shares.weeks.iter().map(|week| week.planned_cents).sum::<i64>(), 50_000);
    }

    #[test]
    fn envelope_carry_keeps_a_positive_leftover_only() {
        assert_eq!(carry_forward(4_000, 10_000, 9_000, true), 5_000);
        assert_eq!(carry_forward(4_000, 10_000, 15_000, true), 0);
        assert_eq!(carry_forward(4_000, 10_000, 9_000, false), 0);
    }

    #[test]
    fn savings_rule_is_unchecked_until_an_account_is_marked() {
        let waiting = evaluate_rule(PlanRole::Savings, 20_000, 0, false, 100_000, true);
        assert!(!waiting.checked);
        let no_income = evaluate_rule(PlanRole::Spending, 0, 0, false, 0, true);
        assert!(!no_income.checked);
        let miss = evaluate_rule(PlanRole::Spending, 10_000, 12_000, false, 100_000, true);
        assert!(miss.checked && !miss.met && miss.difference_cents == 2_000);
        let saved = evaluate_rule(PlanRole::Savings, 20_000, 20_000, true, 100_000, true);
        assert!(saved.checked && saved.met);
    }

    #[test]
    fn recurring_dates_step_by_week_and_month() {
        assert_eq!(
            advance_recurring_on("2026-12-31", Cadence::Daily, None).unwrap(),
            "2027-01-01"
        );
        assert_eq!(
            advance_recurring_on("2026-12-08", Cadence::Weekly, None).unwrap(),
            "2026-12-15"
        );
        assert_eq!(
            advance_recurring_on("2026-01-31", Cadence::Monthly, Some(31)).unwrap(),
            "2026-02-28"
        );
        assert_eq!(
            advance_recurring_on("2026-02-28", Cadence::Monthly, Some(31)).unwrap(),
            "2026-03-31"
        );
    }
}
