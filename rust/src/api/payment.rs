//! Bezahlen unter Freunden: Anfragen, eigene Angaben, Gruppenkasse.
//! Betraege sind immer Cent.

use super::account::text;
use crate::core;
use crate::slots::{account, for_room};

pub enum PaymentKind {
    Request,
    Paid,
    Received,
    Expense,
}

impl From<core::PaymentKind> for PaymentKind {
    fn from(v: core::PaymentKind) -> Self {
        match v {
            core::PaymentKind::Request => Self::Request,
            core::PaymentKind::Paid => Self::Paid,
            core::PaymentKind::Received => Self::Received,
            core::PaymentKind::Expense => Self::Expense,
        }
    }
}

pub enum PaymentState {
    Open,
    Paid,
    Received,
}

impl From<core::PaymentState> for PaymentState {
    fn from(v: core::PaymentState) -> Self {
        match v {
            core::PaymentState::Open => Self::Open,
            core::PaymentState::Paid => Self::Paid,
            core::PaymentState::Received => Self::Received,
        }
    }
}

pub enum PayeeTrust {
    New,
    Known,
    Changed,
}

impl From<core::PayeeTrust> for PayeeTrust {
    fn from(v: core::PayeeTrust) -> Self {
        match v {
            core::PayeeTrust::New => Self::New,
            core::PayeeTrust::Known => Self::Known,
            core::PayeeTrust::Changed => Self::Changed,
        }
    }
}

/// Eine Zahlung im Verlauf. Simul zeigt nur Angaben, es loest keine aus.
pub struct PaymentInfo {
    pub kind: PaymentKind,
    pub cents: u32,
    pub purpose: String,
    pub peer: Option<String>,
    pub request: Option<String>,
    pub state: PaymentState,
    pub transfer: Option<PaymentTransferInfo>,
    pub links: Vec<PaymentLinkInfo>,
    pub shares: Vec<PaymentShareInfo>,
    pub in_ledger: bool,
}

impl From<core::Payment> for PaymentInfo {
    fn from(v: core::Payment) -> Self {
        Self {
            kind: v.kind.into(),
            cents: v.cents,
            purpose: v.purpose,
            peer: v.peer,
            request: v.request,
            state: v.state.into(),
            transfer: v.transfer.map(Into::into),
            links: v.links.into_iter().map(Into::into).collect(),
            shares: v.shares.into_iter().map(Into::into).collect(),
            in_ledger: v.in_ledger,
        }
    }
}

/// Bankverbindung. `code` ist der Inhalt des QR-Codes fuer Banking-Apps.
pub struct PaymentTransferInfo {
    pub name: String,
    pub iban: String,
    pub code: Option<String>,
}

impl From<core::PaymentTransfer> for PaymentTransferInfo {
    fn from(v: core::PaymentTransfer) -> Self {
        Self {
            name: v.name,
            iban: v.iban,
            code: v.code,
        }
    }
}

pub struct PaymentLinkInfo {
    pub provider: String,
    pub url: String,
}

impl From<core::PaymentLink> for PaymentLinkInfo {
    fn from(v: core::PaymentLink) -> Self {
        Self {
            provider: v.provider,
            url: v.url,
        }
    }
}

pub struct PaymentShareInfo {
    pub user_id: String,
    pub cents: u32,
}

impl From<core::PaymentShare> for PaymentShareInfo {
    fn from(v: core::PaymentShare) -> Self {
        Self {
            user_id: v.user_id,
            cents: v.cents,
        }
    }
}

pub struct MemberInfo {
    pub user_id: String,
    pub name: String,
    pub is_own: bool,
}

impl From<core::Member> for MemberInfo {
    fn from(v: core::Member) -> Self {
        Self {
            user_id: v.user_id,
            name: v.name,
            is_own: v.is_own,
        }
    }
}

/// Stand der Gruppenkasse eines Raums.
pub struct LedgerInfo {
    pub entries: Vec<LedgerEntryInfo>,
    pub people: Vec<LedgerPersonInfo>,
    pub transfers: Vec<LedgerTransferInfo>,
    pub unreadable: u32,
}

impl From<core::Ledger> for LedgerInfo {
    fn from(v: core::Ledger) -> Self {
        Self {
            entries: v.entries.into_iter().map(Into::into).collect(),
            people: v.people.into_iter().map(Into::into).collect(),
            transfers: v.transfers.into_iter().map(Into::into).collect(),
            unreadable: v.unreadable,
        }
    }
}

pub struct LedgerEntryInfo {
    pub event_id: String,
    pub kind: PaymentKind,
    pub sender: String,
    pub timestamp_ms: u64,
    pub cents: u32,
    pub purpose: String,
    pub peer: Option<String>,
    pub shares: Vec<PaymentShareInfo>,
}

impl From<core::LedgerEntry> for LedgerEntryInfo {
    fn from(v: core::LedgerEntry) -> Self {
        Self {
            event_id: v.event_id,
            kind: v.kind.into(),
            sender: v.sender,
            timestamp_ms: v.timestamp_ms,
            cents: v.cents,
            purpose: v.purpose,
            peer: v.peer,
            shares: v.shares.into_iter().map(Into::into).collect(),
        }
    }
}

/// Jemand in der Gruppenkasse. Positiv: bekommt noch Geld.
pub struct LedgerPersonInfo {
    pub user_id: String,
    pub name: String,
    pub cents: f64,
}

impl From<core::LedgerPerson> for LedgerPersonInfo {
    fn from(v: core::LedgerPerson) -> Self {
        Self {
            user_id: v.user_id,
            name: v.name,
            cents: v.cents as f64,
        }
    }
}

pub struct LedgerTransferInfo {
    pub from: String,
    pub to: String,
    pub cents: u32,
}

impl From<core::LedgerTransfer> for LedgerTransferInfo {
    fn from(v: core::LedgerTransfer) -> Self {
        Self {
            from: v.from,
            to: v.to,
            cents: v.cents,
        }
    }
}

/// Eigene Angaben, um Geld zu empfangen. Leere Felder heissen: nicht nutzen.
pub struct PaymentProfileInfo {
    pub name: String,
    pub iban: String,
    pub links: Vec<String>,
}

pub async fn payment_profile() -> Result<PaymentProfileInfo, String> {
    let p = account().await?.payment_profile().await.map_err(text)?;
    Ok(PaymentProfileInfo {
        name: p.name,
        iban: p.iban,
        links: p.links,
    })
}

/// Prueft und speichert die eigenen Angaben, nur auf diesem Geraet.
pub async fn set_payment_profile(profile: PaymentProfileInfo) -> Result<(), String> {
    let profile = core::PaymentProfile {
        name: profile.name,
        iban: profile.iban,
        links: profile.links,
    };
    let account = account().await?;
    account.set_payment_profile(profile).await.map_err(text)
}

/// Bittet jemanden im Raum um Geld.
pub async fn request_payment(
    room_id: String,
    to: String,
    cents: u32,
    purpose: String,
    in_ledger: bool,
) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account
        .request_payment(&room_id, &to, cents, &purpose, in_ledger)
        .await
        .map_err(text)
}

/// Der Zahler meldet eine Anfrage als bezahlt.
pub async fn mark_paid(room_id: String, event_id: String) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account.mark_paid(&room_id, &event_id).await.map_err(text)
}

/// Der Empfaenger bestaetigt, dass das Geld da ist.
pub async fn confirm_payment(room_id: String, event_id: String) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account
        .confirm_payment(&room_id, &event_id)
        .await
        .map_err(text)
}

/// Ob dieses Konto schon einmal an dieselbe Bankverbindung gezahlt hat.
pub async fn payee_trust(room_id: String, event_id: String) -> Result<PayeeTrust, String> {
    let account = for_room(&room_id).await?;
    let trust = account.payee_trust(&room_id, &event_id).await;
    trust.map(Into::into).map_err(text)
}

/// Traegt eine Ausgabe in die Gruppenkasse ein, zu gleichen Teilen.
pub async fn add_expense(
    room_id: String,
    cents: u32,
    purpose: String,
    users: Vec<String>,
) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account
        .add_expense(&room_id, cents, &purpose, &users)
        .await
        .map_err(text)
}

/// Traegt ein, dass jemand seine Schulden bezahlt hat, zum Beispiel bar.
pub async fn settle_debt(room_id: String, from: String, cents: u32) -> Result<(), String> {
    let account = for_room(&room_id).await?;
    account
        .settle_debt(&room_id, &from, cents)
        .await
        .map_err(text)
}

pub async fn ledger(room_id: String) -> Result<LedgerInfo, String> {
    let ledger = for_room(&room_id).await?.ledger(&room_id).await;
    ledger.map(Into::into).map_err(text)
}

/// Wer im Raum ist, das eigene Konto zuerst.
pub async fn room_members(room_id: String) -> Result<Vec<MemberInfo>, String> {
    let members = for_room(&room_id)
        .await?
        .members(&room_id)
        .await
        .map_err(text)?;
    Ok(members.into_iter().map(Into::into).collect())
}
