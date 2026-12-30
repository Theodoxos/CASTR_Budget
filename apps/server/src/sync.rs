use base64::Engine;
use budget_core::{parse_decimal_to_cents, unix_to_date, AccountKind, TxKind};
use db::{Db, ImportReport, ImportRow, NewAccount};
use serde::Deserialize;

#[derive(Deserialize)]
struct SimplefinSecret {
    access_url: String,
}

#[derive(Deserialize)]
struct SimplefinResponse {
    #[serde(default)]
    accounts: Vec<SimplefinAccount>,
}

#[derive(Deserialize)]
struct SimplefinAccount {
    id: String,
    name: String,
    #[serde(default)]
    transactions: Vec<SimplefinTransaction>,
}

#[derive(Deserialize)]
struct SimplefinTransaction {
    id: String,
    posted: i64,
    amount: String,
    #[serde(default)]
    description: String,
    #[serde(default)]
    pending: bool,
}

#[derive(Deserialize)]
struct GocardlessSecret {
    secret_id: String,
    secret_key: String,
    requisition_id: String,
}

#[derive(Deserialize)]
struct TokenResponse {
    access: String,
}

#[derive(Deserialize)]
struct RequisitionResponse {
    #[serde(default)]
    accounts: Vec<String>,
}

#[derive(Deserialize)]
struct AccountDetailsResponse {
    #[serde(default)]
    account: AccountDetails,
}

#[derive(Deserialize, Default)]
struct AccountDetails {
    #[serde(default, rename = "cashAccountType")]
    cash_account_type: Option<String>,
    #[serde(default)]
    name: Option<String>,
    #[serde(default)]
    iban: Option<String>,
}

#[derive(Deserialize)]
struct TransactionsResponse {
    transactions: BookedTransactions,
}

#[derive(Deserialize)]
struct BookedTransactions {
    #[serde(default)]
    booked: Vec<GocardlessTransaction>,
}

#[derive(Deserialize)]
struct GocardlessTransaction {
    #[serde(default, rename = "transactionId")]
    transaction_id: Option<String>,
    #[serde(default, rename = "internalTransactionId")]
    internal_transaction_id: Option<String>,
    #[serde(default, rename = "bookingDate")]
    booking_date: Option<String>,
    #[serde(rename = "transactionAmount")]
    transaction_amount: MoneyAmount,
    #[serde(default, rename = "remittanceInformationUnstructured")]
    remittance: Option<String>,
    #[serde(default, rename = "creditorName")]
    creditor_name: Option<String>,
    #[serde(default, rename = "debtorName")]
    debtor_name: Option<String>,
}

#[derive(Deserialize)]
struct MoneyAmount {
    amount: String,
}

pub(crate) struct RemoteAccount {
    external_id: String,
    name: String,
    kind: AccountKind,
    transactions: Vec<RemoteTransaction>,
}

struct RemoteTransaction {
    external_id: String,
    posted_on: String,
    payee: String,
    amount_cents: i64,
    kind: TxKind,
}

pub async fn fetch_remote(
    client: &reqwest::Client,
    provider: &str,
    secret: &str,
) -> Result<(Vec<RemoteAccount>, u32), db::DbError> {
    match provider {
        "simplefin" => simplefin_accounts(client, secret).await,
        "gocardless" => {
            let accounts = gocardless_accounts(client, secret).await?;
            Ok((accounts, 0))
        }
        other => Err(db::DbError::Message(format!("unknown provider {other}"))),
    }
}

pub fn import_remote(
    database: &Db,
    accounts: Vec<RemoteAccount>,
    extra_skipped: u32,
) -> Result<ImportReport, db::DbError> {
    let mut rows = Vec::new();
    for account in accounts {
        let local = ensure_account(database, &account.external_id, &account.name, account.kind)?;
        for transaction in account.transactions {
            rows.push(ImportRow {
                account_id: local.id.clone(),
                posted_on: transaction.posted_on,
                payee: transaction.payee,
                amount_cents: transaction.amount_cents,
                kind: transaction.kind,
                category_id: None,
                counterparty_account_id: None,
                external_id: transaction.external_id,
            });
        }
    }
    let mut report = database.apply_import(&rows)?;
    report.skipped += extra_skipped;
    Ok(report)
}

pub fn claim_url_from_setup_token(token: &str) -> Result<String, db::DbError> {
    let trimmed = token.trim();
    if trimmed.is_empty() {
        return Err(db::DbError::Message("a SimpleFIN setup token is required".into()));
    }
    if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
        return Ok(trimmed.to_string());
    }
    let decoded = decode_setup_token(trimmed)?;
    let url = String::from_utf8(decoded)
        .map_err(|_| db::DbError::Message("SimpleFIN setup token is not valid text".into()))?;
    let url = url.trim();
    if !url.starts_with("http://") && !url.starts_with("https://") {
        return Err(db::DbError::Message(
            "SimpleFIN setup token did not contain a claim URL".into(),
        ));
    }
    Ok(url.to_string())
}

pub async fn claim_access_url(client: &reqwest::Client, setup_token: &str) -> Result<String, db::DbError> {
    let claim_url = claim_url_from_setup_token(setup_token)?;
    let response = client
        .post(&claim_url)
        .send()
        .await
        .map_err(|err| db::DbError::Message(format!("SimpleFIN claim failed: {err}")))?;
    if !response.status().is_success() {
        return Err(db::DbError::Message(format!(
            "SimpleFIN claim returned {}",
            response.status()
        )));
    }
    let access_url = response
        .text()
        .await
        .map_err(|err| db::DbError::Message(format!("SimpleFIN claim was not readable: {err}")))?;
    let access_url = access_url.trim();
    if access_url.is_empty() {
        return Err(db::DbError::Message("SimpleFIN claim returned an empty access URL".into()));
    }
    Ok(access_url.to_string())
}

fn decode_setup_token(token: &str) -> Result<Vec<u8>, db::DbError> {
    let compact = token.replace(['\n', '\r', ' '], "");
    let engines = [
        base64::engine::general_purpose::URL_SAFE_NO_PAD,
        base64::engine::general_purpose::URL_SAFE,
        base64::engine::general_purpose::STANDARD_NO_PAD,
        base64::engine::general_purpose::STANDARD,
    ];
    for engine in engines {
        if let Ok(bytes) = engine.decode(&compact) {
            return Ok(bytes);
        }
    }
    Err(db::DbError::Message("SimpleFIN setup token is not valid base64".into()))
}

fn remote_from_simplefin(body: SimplefinResponse) -> Result<(Vec<RemoteAccount>, u32), db::DbError> {
    let mut accounts = Vec::new();
    let mut skipped = 0;
    for account in body.accounts {
        let kind = kind_from_name(&account.name);
        let mut transactions = Vec::new();
        for transaction in account.transactions {
            if transaction.pending {
                continue;
            }
            let cents = parse_decimal_to_cents(&transaction.amount).map_err(db::DbError::from)?;
            if cents == 0 {
                continue;
            }
            if kind.is_debt() && cents > 0 {
                skipped += 1;
                continue;
            }
            let posted_on = unix_to_date(transaction.posted).map_err(db::DbError::from)?;
            transactions.push(RemoteTransaction {
                external_id: format!("simplefin:{}", transaction.id),
                posted_on,
                payee: if transaction.description.trim().is_empty() {
                    "SimpleFIN".into()
                } else {
                    transaction.description
                },
                amount_cents: cents.abs(),
                kind: TxKind::Expense,
            });
        }
        accounts.push(RemoteAccount {
            external_id: format!("simplefin:{}", account.id),
            kind,
            name: account.name,
            transactions,
        });
    }
    Ok((accounts, skipped))
}

async fn simplefin_accounts(
    client: &reqwest::Client,
    secret: &str,
) -> Result<(Vec<RemoteAccount>, u32), db::DbError> {
    let parsed: SimplefinSecret = serde_json::from_str(secret)
        .map_err(|_| db::DbError::Message("SimpleFIN connection is missing an access URL".into()))?;
    let url = reqwest::Url::parse(parsed.access_url.trim())
        .map_err(|_| db::DbError::Message("SimpleFIN access URL is invalid".into()))?;
    let username = url.username().to_string();
    let password = url.password().unwrap_or("").to_string();
    let mut clean = url.clone();
    let _ = clean.set_username("");
    let _ = clean.set_password(None);
    let base = clean.as_str().trim_end_matches('/').to_string();
    let accounts_url = if base.ends_with("/accounts") {
        base
    } else {
        format!("{base}/accounts")
    };
    let start = time::OffsetDateTime::now_utc().unix_timestamp() - 365 * 24 * 60 * 60;
    let response = client
        .get(format!("{accounts_url}?start-date={start}"))
        .basic_auth(username, Some(password))
        .send()
        .await
        .map_err(|err| db::DbError::Message(format!("SimpleFIN request failed: {err}")))?;
    if !response.status().is_success() {
        return Err(db::DbError::Message(format!(
            "SimpleFIN returned {}",
            response.status()
        )));
    }
    let body: SimplefinResponse = response
        .json()
        .await
        .map_err(|err| db::DbError::Message(format!("SimpleFIN response was not readable: {err}")))?;
    remote_from_simplefin(body)
}

async fn gocardless_accounts(
    client: &reqwest::Client,
    secret: &str,
) -> Result<Vec<RemoteAccount>, db::DbError> {
    let parsed: GocardlessSecret = serde_json::from_str(secret).map_err(|_| {
        db::DbError::Message("GoCardless connection needs secret_id, secret_key, and requisition_id".into())
    })?;
    let token_response = client
        .post("https://bankaccountdata.gocardless.com/api/v2/token/new/")
        .json(&serde_json::json!({
            "secret_id": parsed.secret_id,
            "secret_key": parsed.secret_key
        }))
        .send()
        .await
        .map_err(|err| db::DbError::Message(format!("GoCardless token request failed: {err}")))?;
    if !token_response.status().is_success() {
        return Err(db::DbError::Message(format!(
            "GoCardless token request returned {}",
            token_response.status()
        )));
    }
    let token: TokenResponse = token_response
        .json()
        .await
        .map_err(|err| db::DbError::Message(format!("GoCardless token was not readable: {err}")))?;
    let requisition: RequisitionResponse = client
        .get(format!(
            "https://bankaccountdata.gocardless.com/api/v2/requisitions/{}/",
            parsed.requisition_id
        ))
        .bearer_auth(&token.access)
        .send()
        .await
        .map_err(|err| db::DbError::Message(format!("GoCardless requisition failed: {err}")))?
        .error_for_status()
        .map_err(|err| db::DbError::Message(format!("GoCardless requisition returned {err}")))?
        .json()
        .await
        .map_err(|err| db::DbError::Message(format!("GoCardless requisition was not readable: {err}")))?;

    let mut accounts = Vec::new();
    for account_id in requisition.accounts {
        let details = client
            .get(format!(
                "https://bankaccountdata.gocardless.com/api/v2/accounts/{account_id}/details/"
            ))
            .bearer_auth(&token.access)
            .send()
            .await
            .ok()
            .and_then(|response| if response.status().is_success() { Some(response) } else { None });
        let details: AccountDetailsResponse = match details {
            Some(response) => response.json().await.unwrap_or_default(),
            None => AccountDetailsResponse::default(),
        };
        let name = details
            .account
            .name
            .or(details.account.iban)
            .unwrap_or_else(|| format!("GoCardless {account_id}"));
        let kind = match details.account.cash_account_type.as_deref() {
            Some(value) if value.eq_ignore_ascii_case("CARD") || value.eq_ignore_ascii_case("CREDIT") => {
                AccountKind::Credit
            }
            Some(value) if value.eq_ignore_ascii_case("LOAN") => AccountKind::Loan,
            _ => kind_from_name(&name),
        };
        let tx_response = client
            .get(format!(
                "https://bankaccountdata.gocardless.com/api/v2/accounts/{account_id}/transactions/"
            ))
            .bearer_auth(&token.access)
            .send()
            .await
            .map_err(|err| db::DbError::Message(format!("GoCardless transactions failed: {err}")))?;
        if !tx_response.status().is_success() {
            return Err(db::DbError::Message(format!(
                "GoCardless transactions returned {}",
                tx_response.status()
            )));
        }
        let body: TransactionsResponse = tx_response.json().await.map_err(|err| {
            db::DbError::Message(format!("GoCardless transactions were not readable: {err}"))
        })?;
        let mut transactions = Vec::new();
        for (index, transaction) in body.transactions.booked.into_iter().enumerate() {
            let Some(posted_on) = transaction.booking_date else {
                continue;
            };
            let cents = parse_decimal_to_cents(&transaction.transaction_amount.amount)
                .map_err(db::DbError::from)?;
            if cents == 0 {
                continue;
            }
            let payee = transaction
                .remittance
                .or(transaction.creditor_name)
                .or(transaction.debtor_name)
                .unwrap_or_else(|| "GoCardless".into());
            let external = transaction
                .transaction_id
                .or(transaction.internal_transaction_id)
                .unwrap_or_else(|| format!("{posted_on}:{cents}:{index}"));
            transactions.push(RemoteTransaction {
                external_id: format!("gocardless:{external}"),
                posted_on,
                payee,
                amount_cents: cents.abs(),
                kind: TxKind::Expense,
            });
        }
        accounts.push(RemoteAccount {
            external_id: format!("gocardless:{account_id}"),
            name,
            kind,
            transactions,
        });
    }
    Ok(accounts)
}

fn ensure_account(
    database: &Db,
    external_id: &str,
    name: &str,
    kind: AccountKind,
) -> Result<db::Account, db::DbError> {
    if let Some(account) = database.account_by_external(external_id)? {
        return Ok(account);
    }
    database.create_account(NewAccount {
        name: name.to_string(),
        kind: kind.as_str().to_string(),
        opening_balance_cents: 0,
        external_id: Some(external_id.to_string()),
        credit_limit_cents: None,
        category_id: None,
        crypto_amount: None,
    })
}

fn kind_from_name(name: &str) -> AccountKind {
    let lower = name.to_ascii_lowercase();
    if lower.contains("loan") || lower.contains("mortgage") {
        AccountKind::Loan
    } else if lower.contains("credit")
        || lower.contains("card")
        || lower.contains("visa")
        || lower.contains("mastercard")
        || lower.contains("amex")
        || lower.contains("american express")
        || lower.contains("discover")
    {
        AccountKind::Credit
    } else if lower.contains("saving") {
        AccountKind::Savings
    } else if lower.contains("cash") {
        AccountKind::Cash
    } else {
        AccountKind::Checking
    }
}

impl Default for AccountDetailsResponse {
    fn default() -> Self {
        Self {
            account: AccountDetails::default(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn claim_url_passes_through_https() {
        let url = "https://bridge.example/simplefin/claim/abc";
        assert_eq!(claim_url_from_setup_token(url).unwrap(), url);
    }

    #[test]
    fn kind_from_name_treats_visa_as_credit() {
        assert_eq!(kind_from_name("Chase Visa"), AccountKind::Credit);
        assert_eq!(kind_from_name("Everyday Checking"), AccountKind::Checking);
    }

    #[test]
    fn claim_url_decodes_url_safe_base64() {
        let claim = "https://bridge.example/simplefin/claim/abc";
        let token = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(claim.as_bytes());
        assert_eq!(claim_url_from_setup_token(&token).unwrap(), claim);
    }

    #[test]
    fn maps_simplefin_fixture_and_skips_pending() {
        let body: SimplefinResponse = serde_json::from_str(
            r#"{
                "accounts": [
                    {
                        "id": "chk",
                        "name": "Checking",
                        "transactions": [
                            {
                                "id": "in1",
                                "posted": 1704067200,
                                "amount": "12.34",
                                "description": "Payroll"
                            },
                            {
                                "id": "pend",
                                "posted": 1704153600,
                                "amount": "-9.00",
                                "description": "Pending coffee",
                                "pending": true
                            }
                        ]
                    },
                    {
                        "id": "sav",
                        "name": "Savings",
                        "transactions": [
                            {
                                "id": "out1",
                                "posted": 1704067200,
                                "amount": "-5.00",
                                "description": ""
                            }
                        ]
                    },
                    {
                        "id": "visa",
                        "name": "Visa Credit",
                        "transactions": [
                            {
                                "id": "buy",
                                "posted": 1704067200,
                                "amount": "-20.00",
                                "description": "Store"
                            },
                            {
                                "id": "pay",
                                "posted": 1704153600,
                                "amount": "20.00",
                                "description": "Payment Thank You"
                            }
                        ]
                    }
                ]
            }"#,
        )
        .unwrap();
        let (accounts, skipped) = remote_from_simplefin(body).unwrap();
        assert_eq!(skipped, 1);
        assert_eq!(accounts.len(), 3);
        assert_eq!(accounts[0].external_id, "simplefin:chk");
        assert_eq!(accounts[0].kind, AccountKind::Checking);
        assert_eq!(accounts[0].transactions.len(), 1);
        assert_eq!(accounts[0].transactions[0].payee, "Payroll");
        assert_eq!(accounts[0].transactions[0].amount_cents, 1234);
        assert_eq!(accounts[0].transactions[0].kind, TxKind::Expense);
        assert_eq!(accounts[0].transactions[0].posted_on, "2024-01-01");
        assert_eq!(accounts[1].kind, AccountKind::Savings);
        assert_eq!(accounts[1].transactions[0].payee, "SimpleFIN");
        assert_eq!(accounts[1].transactions[0].amount_cents, 500);
        assert_eq!(accounts[1].transactions[0].kind, TxKind::Expense);
        assert_eq!(accounts[1].transactions[0].external_id, "simplefin:out1");
        assert_eq!(accounts[2].kind, AccountKind::Credit);
        assert_eq!(accounts[2].transactions.len(), 1);
        assert_eq!(accounts[2].transactions[0].payee, "Store");
        assert_eq!(accounts[2].transactions[0].kind, TxKind::Expense);
    }
}
