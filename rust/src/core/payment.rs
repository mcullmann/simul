//! Bezahlen unter Freunden: Zahlungsanfragen und Gruppenkasse.
//!
//! Simul fasst nie Geld an und loest keine Zahlung aus. Es verschickt nur
//! Angaben, aus denen der Zahler in seiner Banking-App oder beim Anbieter
//! selbst eine Zahlung macht. Ob Geld angekommen ist, bestaetigt der Empfaenger.
//!
//! Alles laeuft als Nachricht im Chat, aber nur in verschluesselten Raeumen:
//! Eine IBAN soll der Server nicht lesen koennen. Andere Clients zeigen den
//! Ersatztext, mit dem sich genauso bezahlen laesst.

use std::collections::{BTreeMap, HashMap, HashSet};

use matrix_sdk::{
    room::MessagesOptions,
    ruma::{
        events::{
            room::message::Relation, AnySyncMessageLikeEvent, AnySyncTimelineEvent,
            SyncMessageLikeEvent,
        },
        serde::Raw,
        EventId, OwnedEventId, OwnedRoomId, UInt, UserId,
    },
    Room, RoomMemberships,
};
use serde::{de::DeserializeOwned, Deserialize, Serialize};
use serde_json::{json, Value};

use super::{
    Account, CoreError, Ledger, LedgerEntry, LedgerPerson, LedgerTransfer, Member, Message,
    PayeeTrust, Payment, PaymentKind, PaymentLink, PaymentProfile, PaymentShare, PaymentState,
    PaymentTransfer,
};

/// Feld in der Nachricht, das die Zahlung enthaelt.
const FIELD: &str = "app.simul.payment";
const PROFILE_KEY: &[u8] = b"app.simul.payment.profile";
const PAYEES_KEY: &[u8] = b"app.simul.payment.payees";
/// Eine Million Euro. Mehr ist unter Freunden ein Tippfehler.
const MAX_CENTS: u32 = 100_000_000;
/// So lang darf der Verwendungszweck einer SEPA-Ueberweisung sein.
const MAX_PURPOSE: usize = 140;
const MAX_NAME: usize = 70;
/// Mehr Bytes fasst der QR-Code fuer Ueberweisungen nicht (EPC069-12).
const MAX_CODE: usize = 331;

#[derive(Debug, Clone, Serialize, Deserialize)]
struct Envelope {
    v: u32,
    /// Aeltester Eintrag der Gruppenkasse, den der Absender kennt. Weiter
    /// zurueck muss niemand suchen, um die Kasse vollstaendig zu haben.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    since: Option<OwnedEventId>,
    #[serde(flatten)]
    content: Content,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
enum Content {
    /// Der Absender bittet `to` um Geld.
    Request {
        to: String,
        cents: u32,
        purpose: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        name: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        iban: Option<String>,
        #[serde(default)]
        links: Vec<String>,
        /// Gehoert zur Gruppenkasse und gleicht sie aus, sobald das Geld da ist.
        #[serde(default)]
        ledger: bool,
    },
    /// Der Zahler sagt, dass er bezahlt hat.
    Paid { request: OwnedEventId, cents: u32 },
    /// Der Absender hat Geld von `from` bekommen.
    Received {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        request: Option<OwnedEventId>,
        from: String,
        cents: u32,
        #[serde(default)]
        ledger: bool,
    },
    /// Der Absender hat fuer die Gruppe bezahlt.
    Expense {
        cents: u32,
        purpose: String,
        shares: Vec<Share>,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct Share {
    user: String,
    cents: u32,
}

impl Content {
    fn cents(&self) -> u32 {
        match self {
            Self::Request { cents, .. }
            | Self::Paid { cents, .. }
            | Self::Received { cents, .. }
            | Self::Expense { cents, .. } => *cents,
        }
    }

    /// Prueft, was ein Absender schickt. Nichts davon ist vertrauenswuerdig.
    fn is_valid(&self) -> bool {
        if !(1..=MAX_CENTS).contains(&self.cents()) {
            return false;
        }
        match self {
            Self::Expense { cents, shares, .. } => {
                let users: HashSet<_> = shares.iter().map(|s| &s.user).collect();
                let sum: u64 = shares.iter().map(|s| u64::from(s.cents)).sum();
                !shares.is_empty() && users.len() == shares.len() && sum == u64::from(*cents)
            }
            Self::Request { iban, .. } => iban.as_deref().is_none_or(|i| check_iban(i).is_ok()),
            _ => true,
        }
    }

    fn in_ledger(&self) -> bool {
        matches!(
            self,
            Self::Expense { .. } | Self::Received { ledger: true, .. }
        )
    }

    /// Eine Zeile fuer Chatliste, Zitate und Benachrichtigungen. Ohne IBAN.
    fn short(&self) -> String {
        let with = |text: String, purpose: &str| {
            if purpose.is_empty() {
                text
            } else {
                format!("{text} für {purpose}")
            }
        };
        let amount = euros(self.cents());
        match self {
            Self::Request { purpose, .. } => with(format!("Zahlungsanfrage: {amount}"), purpose),
            Self::Paid { .. } => format!("Als bezahlt markiert: {amount}"),
            Self::Received { .. } => format!("Geld erhalten: {amount}"),
            Self::Expense { purpose, .. } => with(format!("Gruppenkasse: {amount}"), purpose),
        }
    }

    /// Text fuer Clients, die Zahlungen nicht kennen.
    fn fallback(&self) -> String {
        let mut text = self.short();
        if let Self::Request {
            name, iban, links, ..
        } = self
        {
            if let (Some(name), Some(iban)) = (name, iban) {
                text.push_str(&format!("\nEmpfänger: {name}\nIBAN: {}", spaced(iban)));
            }
            for link in links {
                text.push_str(&format!("\n{link}"));
            }
        }
        text
    }
}

/// Die Zahlung im Inhalt einer Nachricht, sofern er eine gueltige enthaelt.
///
/// Fuer andere Clients ist es eine gewoehnliche Textnachricht. Die Angaben
/// stehen in einem eigenen Feld daneben, deshalb wird der rohe Inhalt gelesen.
fn parse<T>(content: &Raw<T>) -> Option<Envelope> {
    let envelope: Envelope = content.get_field(FIELD).ok()??;
    (envelope.v == 1 && envelope.content.is_valid()).then_some(envelope)
}

/// Wie [`parse`], fuer ein ganzes Ereignis.
fn parse_event<T>(event: &Raw<T>) -> Option<Envelope> {
    parse(&event.get_field::<Raw<Value>>("content").ok()??)
}

/// Kurztext ohne IBAN, wenn das Ereignis eine Zahlung ist.
pub(super) fn short_text<T>(event: &Raw<T>) -> Option<String> {
    Some(parse_event(event)?.content.short())
}

/// Wie [`short_text`], fuer den Inhalt einer noch nicht gesendeten Nachricht.
pub(super) fn short_text_of_content<T>(content: &Raw<T>) -> Option<String> {
    Some(parse(content)?.content.short())
}

/// Die Zahlung fuer die Anzeige, dazu ihr Kurztext.
pub(super) fn describe<T>(event: &Raw<T>) -> Option<(String, Payment)> {
    let content = parse_event(event)?.content;
    let text = content.short();
    let mut payment = Payment {
        kind: PaymentKind::Request,
        cents: content.cents(),
        purpose: String::new(),
        peer: None,
        request: None,
        state: PaymentState::Open,
        transfer: None,
        links: Vec::new(),
        shares: Vec::new(),
        in_ledger: content.in_ledger(),
    };
    match content {
        Content::Request {
            to,
            cents,
            purpose,
            name,
            iban,
            links,
            ledger,
        } => {
            payment.transfer = name.zip(iban).map(|(name, iban)| PaymentTransfer {
                code: transfer_code(&name, &iban, cents, &purpose),
                iban: spaced(&iban),
                name: one_line(&name, MAX_NAME),
            });
            payment.links = links
                .iter()
                .filter_map(|l| pay_link(l, Some(cents)).ok())
                .collect();
            payment.purpose = one_line(&purpose, MAX_PURPOSE);
            payment.peer = Some(to);
            payment.in_ledger = ledger;
        }
        Content::Paid { request, .. } => {
            payment.kind = PaymentKind::Paid;
            payment.request = Some(request.to_string());
        }
        Content::Received { request, from, .. } => {
            payment.kind = PaymentKind::Received;
            payment.request = request.map(|r| r.to_string());
            payment.peer = Some(from);
        }
        Content::Expense {
            purpose, shares, ..
        } => {
            payment.kind = PaymentKind::Expense;
            payment.purpose = one_line(&purpose, MAX_PURPOSE);
            payment.shares = to_shares(shares);
        }
    }
    Some((text, payment))
}

/// Traegt bei jeder Anfrage ein, ob sie bezahlt und bestaetigt ist. „Bezahlt“
/// zaehlt nur vom Zahler, „erhalten“ nur von dem, der angefragt hat.
pub(super) fn apply_states(messages: &mut [Message]) {
    let mut paid = HashSet::new();
    let mut received = HashSet::new();
    for message in messages.iter() {
        let Some(payment) = &message.payment else {
            continue;
        };
        let Some(request) = &payment.request else {
            continue;
        };
        let mark = (request.clone(), message.sender.clone());
        match payment.kind {
            PaymentKind::Paid => paid.insert(mark),
            PaymentKind::Received => received.insert(mark),
            _ => false,
        };
    }
    for message in messages {
        let (Some(id), Some(payment)) = (&message.event_id, &mut message.payment) else {
            continue;
        };
        if payment.kind != PaymentKind::Request {
            continue;
        }
        let peer = payment.peer.clone().unwrap_or_default();
        payment.state = if received.contains(&(id.clone(), message.sender.clone())) {
            PaymentState::Received
        } else if paid.contains(&(id.clone(), peer)) {
            PaymentState::Paid
        } else {
            PaymentState::Open
        };
    }
}

fn to_shares(shares: Vec<Share>) -> Vec<PaymentShare> {
    shares
        .into_iter()
        .map(|s| PaymentShare {
            user_id: s.user,
            cents: s.cents,
        })
        .collect()
}

// ---------------------------------------------------------------------------
// Bankverbindung und Links

/// `1234567` Cent werden zu `12.345,67 €`.
fn euros(cents: u32) -> String {
    let whole = (cents / 100).to_string();
    let mut grouped = String::new();
    for (i, digit) in whole.chars().enumerate() {
        if i > 0 && (whole.len() - i).is_multiple_of(3) {
            grouped.push('.');
        }
        grouped.push(digit);
    }
    format!("{grouped},{:02} €", cents % 100)
}

/// Eine Zeile ohne Steuerzeichen: Ein Umbruch im Verwendungszweck koennte im
/// QR-Code sonst ein anderes Feld fuellen.
fn one_line(text: &str, max_chars: usize) -> String {
    let clean: String = text
        .chars()
        .map(|c| if c.is_control() { ' ' } else { c })
        .collect();
    let joined = clean.split_whitespace().collect::<Vec<_>>().join(" ");
    let cut: String = joined.chars().take(max_chars).collect();
    cut.trim_end().to_owned()
}

/// Prueft Laenge und Pruefziffer und liefert die IBAN ohne Leerzeichen.
fn check_iban(iban: &str) -> Result<String, CoreError> {
    let iban: String = iban
        .chars()
        .filter(|c| !c.is_whitespace())
        .map(|c| c.to_ascii_uppercase())
        .collect();
    let bytes = iban.as_bytes();
    let shape = (15..=34).contains(&bytes.len())
        && bytes.iter().all(u8::is_ascii_alphanumeric)
        && bytes[..2].iter().all(u8::is_ascii_uppercase)
        && bytes[2..4].iter().all(u8::is_ascii_digit)
        && (!iban.starts_with("DE") || bytes.len() == 22);
    if !shape {
        return Err(CoreError::InvalidIban);
    }
    let remainder = bytes[4..].iter().chain(&bytes[..4]).fold(0u32, |rest, b| {
        let value = u32::from(*b);
        if b.is_ascii_digit() {
            (rest * 10 + value - u32::from(b'0')) % 97
        } else {
            (rest * 100 + value - u32::from(b'A') + 10) % 97
        }
    });
    (remainder == 1)
        .then_some(iban)
        .ok_or(CoreError::InvalidIban)
}

/// In Vierergruppen, wie auf der Karte.
fn spaced(iban: &str) -> String {
    let chars: Vec<char> = iban.chars().filter(|c| !c.is_whitespace()).collect();
    let groups: Vec<String> = chars.chunks(4).map(|c| c.iter().collect()).collect();
    groups.join(" ")
}

/// Laender, fuer die der QR-Code ohne BIC auskommt.
const EEA: [&str; 30] = [
    "AT", "BE", "BG", "CY", "CZ", "DE", "DK", "EE", "ES", "FI", "FR", "GR", "HR", "HU", "IE", "IS",
    "IT", "LI", "LT", "LU", "LV", "MT", "NL", "NO", "PL", "PT", "RO", "SE", "SI", "SK",
];

/// Inhalt des QR-Codes fuer eine SEPA-Ueberweisung (EPC069-12, Version 002).
/// `None`, wenn die IBAN ausserhalb des EWR liegt: Dort waere eine BIC noetig.
fn transfer_code(name: &str, iban: &str, cents: u32, purpose: &str) -> Option<String> {
    let iban = check_iban(iban).ok()?;
    if !EEA.contains(&&iban[..2]) {
        return None;
    }
    let name = one_line(name, MAX_NAME);
    if name.is_empty() {
        return None;
    }
    let mut code = format!(
        "BCD\n002\n1\nSCT\n\n{name}\n{iban}\nEUR{}.{:02}",
        cents / 100,
        cents % 100
    );
    let purpose = one_line(purpose, MAX_PURPOSE);
    if !purpose.is_empty() {
        code.push_str("\n\n\n");
        for c in purpose.chars() {
            if code.len() + c.len_utf8() > MAX_CODE {
                break;
            }
            code.push(c);
        }
    }
    Some(code)
}

/// Prueft einen Zahlungslink. Erlaubt sind nur die Adressen der bekannten
/// Anbieter: Sonst koennte ein Absender auf eine nachgemachte Seite locken.
fn pay_link(link: &str, cents: Option<u32>) -> Result<PaymentLink, CoreError> {
    let link = link.trim();
    let rest = link.strip_prefix("https://").unwrap_or(link);
    let rest = rest.split(['?', '#']).next().unwrap_or_default();
    let (host, path) = rest.split_once('/').ok_or(CoreError::InvalidPaymentLink)?;
    let path = path.trim_end_matches('/');
    let safe = |s: &str| {
        !s.is_empty()
            && s.len() <= 200
            && s.bytes()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.'))
            && s != "."
            && s != ".."
    };
    let paypal = match host.to_ascii_lowercase().as_str() {
        "paypal.me" | "www.paypal.me" => Some(path),
        "paypal.com" | "www.paypal.com" => path.strip_prefix("paypalme/"),
        "share.weropay.eu" => None,
        _ => return Err(CoreError::InvalidPaymentLink),
    };
    if let Some(path) = paypal {
        // Ein mitkopierter Betrag hinter dem Namen faellt weg.
        let name = path.split('/').next().unwrap_or_default();
        if !safe(name) {
            return Err(CoreError::InvalidPaymentLink);
        }
        let url = format!("https://paypal.me/{name}");
        return Ok(PaymentLink {
            provider: "PayPal".to_owned(),
            url: match cents {
                Some(c) => format!("{url}/{}.{:02}EUR", c / 100, c % 100),
                None => url,
            },
        });
    }
    if !host.eq_ignore_ascii_case("share.weropay.eu") || !path.split('/').all(safe) {
        return Err(CoreError::InvalidPaymentLink);
    }
    let url = format!("https://share.weropay.eu/{path}");
    Ok(PaymentLink {
        provider: "Wero".to_owned(),
        url: match cents {
            Some(c) => format!("{url}?a={c}&c=EUR"),
            None => url,
        },
    })
}

/// Wohin das Geld einer Anfrage geht, zum Wiedererkennen beim naechsten Mal.
fn targets(content: &Content) -> Vec<String> {
    let Content::Request { iban, links, .. } = content else {
        return Vec::new();
    };
    let iban = iban.as_deref().and_then(|i| check_iban(i).ok());
    let links = links.iter().filter_map(|l| pay_link(l, None).ok());
    iban.into_iter().chain(links.map(|l| l.url)).collect()
}

fn trust(known: Option<&HashSet<String>>, targets: &[String]) -> PayeeTrust {
    match known {
        None => PayeeTrust::New,
        Some(known) if targets.iter().all(|t| known.contains(t)) => PayeeTrust::Known,
        Some(_) => PayeeTrust::Changed,
    }
}

// ---------------------------------------------------------------------------
// Gruppenkasse

/// Ein Eintrag der Kasse, wie er im Raum steht.
#[derive(Debug, Clone)]
struct Booked {
    event_id: OwnedEventId,
    sender: String,
    timestamp_ms: u64,
    since: Option<OwnedEventId>,
    content: Content,
}

/// Was beim letzten Mal gelesen wurde. Danach genuegt das Neue.
#[derive(Debug, Clone, Default)]
pub(super) struct LedgerCache {
    newest: Option<OwnedEventId>,
    /// Neueste zuerst.
    entries: Vec<Booked>,
}

/// Teilt gleichmaessig. Uebrige Cent gehen einzeln an die ersten.
fn split(cents: u32, users: &[String]) -> Vec<Share> {
    let count = users.len() as u32;
    users
        .iter()
        .zip(0u32..)
        .map(|(user, i)| Share {
            user: user.clone(),
            cents: cents / count + u32::from(i < cents % count),
        })
        .collect()
}

/// Dieselbe Anfrage zaehlt nur einmal als bezahlt, auch wenn zwei Geraete
/// des Empfaengers sie bestaetigt haben. Der aelteste Eintrag gilt.
fn without_repeats(entries: &[Booked]) -> Vec<&Booked> {
    let mut seen = HashSet::new();
    let mut result: Vec<&Booked> = entries
        .iter()
        .rev()
        .filter(|e| match &e.content {
            Content::Received {
                request: Some(request),
                ..
            } => seen.insert((request, &e.sender)),
            _ => true,
        })
        .collect();
    result.reverse();
    result
}

/// Wer wie viel im Plus (bekommt noch) oder Minus (schuldet noch) steht.
fn balances(entries: &[&Booked]) -> BTreeMap<String, i64> {
    let mut result = BTreeMap::new();
    let mut add = |user: &str, cents: i64| {
        *result.entry(user.to_owned()).or_insert(0) += cents;
    };
    for entry in entries {
        match &entry.content {
            Content::Expense { cents, shares, .. } => {
                add(&entry.sender, i64::from(*cents));
                for share in shares {
                    add(&share.user, -i64::from(share.cents));
                }
            }
            Content::Received { from, cents, .. } => {
                add(from, i64::from(*cents));
                add(&entry.sender, -i64::from(*cents));
            }
            _ => {}
        }
    }
    result
}

/// Mit wenigen Zahlungen auf null: Der mit den meisten Schulden zahlt an den,
/// der am meisten bekommt, bis nichts offen ist.
fn settle(balances: &BTreeMap<String, i64>) -> Vec<LedgerTransfer> {
    let mut open = balances.clone();
    let mut result = Vec::new();
    while let (Some((debtor, debt)), Some((creditor, credit))) = (
        open.iter().min_by_key(|(_, c)| **c),
        open.iter().max_by_key(|(_, c)| **c),
    ) {
        let cents = (-debt).min(*credit).min(i64::from(MAX_CENTS));
        if cents <= 0 {
            break;
        }
        let (debtor, creditor) = (debtor.clone(), creditor.clone());
        *open.get_mut(&debtor).expect("eben gelesen") += cents;
        *open.get_mut(&creditor).expect("eben gelesen") -= cents;
        result.push(LedgerTransfer {
            from: debtor,
            to: creditor,
            cents: cents as u32,
        });
    }
    result
}

/// Was in einem Raum-Ereignis fuer die Kasse steckt.
enum Found {
    Entry(Box<Booked>),
    Redaction(OwnedEventId),
    Unreadable,
    Other,
}

fn inspect(raw: &Raw<AnySyncTimelineEvent>) -> Found {
    let Ok(event) = raw.deserialize() else {
        return Found::Other;
    };
    let AnySyncTimelineEvent::MessageLike(event) = event else {
        return Found::Other;
    };
    match event {
        AnySyncMessageLikeEvent::RoomMessage(SyncMessageLikeEvent::Original(event)) => {
            // Zahlungen lassen sich nur loeschen, nicht umschreiben.
            if matches!(event.content.relates_to, Some(Relation::Replacement(_))) {
                return Found::Other;
            }
            match parse_event(raw) {
                Some(envelope) if envelope.content.in_ledger() => Found::Entry(Box::new(Booked {
                    event_id: event.event_id,
                    sender: event.sender.to_string(),
                    timestamp_ms: event.origin_server_ts.0.into(),
                    since: envelope.since,
                    content: envelope.content,
                })),
                _ => Found::Other,
            }
        }
        AnySyncMessageLikeEvent::RoomEncrypted(SyncMessageLikeEvent::Original(_)) => {
            Found::Unreadable
        }
        AnySyncMessageLikeEvent::RoomRedaction(_) => match redacts(raw) {
            Some(id) => Found::Redaction(id),
            None => Found::Other,
        },
        _ => Found::Other,
    }
}

impl Account {
    /// Die eigenen Angaben zum Empfangen. Sie liegen nur auf diesem Geraet, in
    /// der verschluesselten Datenbank.
    pub async fn payment_profile(&self) -> Result<PaymentProfile, CoreError> {
        let mut profile: PaymentProfile = self.load(PROFILE_KEY).await?;
        profile.iban = spaced(&profile.iban);
        Ok(profile)
    }

    /// Prueft und speichert die eigenen Angaben. Leere Felder heissen: nicht nutzen.
    pub async fn set_payment_profile(&self, profile: PaymentProfile) -> Result<(), CoreError> {
        let mut clean = PaymentProfile {
            name: one_line(&profile.name, MAX_NAME),
            ..Default::default()
        };
        if !profile.iban.trim().is_empty() {
            clean.iban = check_iban(&profile.iban)?;
            if clean.name.is_empty() {
                return Err(CoreError::PaymentNameMissing);
            }
        }
        for link in profile.links.iter().filter(|l| !l.trim().is_empty()) {
            clean.links.push(pay_link(link, None)?.url);
        }
        self.store(PROFILE_KEY, &clean).await
    }

    /// Bittet jemanden im Raum um Geld, mit den eigenen Angaben von oben.
    pub async fn request_payment(
        &self,
        room_id: &str,
        to: &str,
        cents: u32,
        purpose: &str,
        in_ledger: bool,
    ) -> Result<(), CoreError> {
        let profile: PaymentProfile = self.load(PROFILE_KEY).await?;
        if profile.iban.is_empty() && profile.links.is_empty() {
            return Err(CoreError::PaymentProfileMissing);
        }
        let has_iban = !profile.iban.is_empty();
        let content = Content::Request {
            to: to.to_owned(),
            cents,
            purpose: one_line(purpose, MAX_PURPOSE),
            name: has_iban.then_some(profile.name),
            iban: has_iban.then_some(profile.iban),
            links: profile.links,
            ledger: in_ledger,
        };
        self.send_payment(room_id, content).await
    }

    /// Meldet dem Empfaenger, dass seine Anfrage bezahlt ist, und merkt sich
    /// seine Bankverbindung als bekannt.
    pub async fn mark_paid(&self, room_id: &str, event_id: &str) -> Result<(), CoreError> {
        let (id, sender, request) = self.payment_request(room_id, event_id).await?;
        let Content::Request { to, cents, .. } = &request else {
            return Err(CoreError::MessageNotFound);
        };
        if self.own_id()? != *to {
            return Err(CoreError::MessageNotFound);
        }
        self.send_payment(
            room_id,
            Content::Paid {
                request: id,
                cents: *cents,
            },
        )
        .await?;
        let mut payees: HashMap<String, HashSet<String>> = self.load(PAYEES_KEY).await?;
        payees.entry(sender).or_default().extend(targets(&request));
        self.store(PAYEES_KEY, &payees).await
    }

    /// Bestaetigt, dass das Geld zu einer eigenen Anfrage angekommen ist.
    pub async fn confirm_payment(&self, room_id: &str, event_id: &str) -> Result<(), CoreError> {
        let (id, sender, request) = self.payment_request(room_id, event_id).await?;
        let Content::Request {
            to, cents, ledger, ..
        } = request
        else {
            return Err(CoreError::MessageNotFound);
        };
        if self.own_id()? != sender {
            return Err(CoreError::MessageNotFound);
        }
        let content = Content::Received {
            request: Some(id),
            from: to,
            cents,
            ledger,
        };
        self.send_payment(room_id, content).await
    }

    /// Ob dieses Konto schon einmal an dieselbe Bankverbindung gezahlt hat.
    pub async fn payee_trust(
        &self,
        room_id: &str,
        event_id: &str,
    ) -> Result<PayeeTrust, CoreError> {
        let (_, sender, request) = self.payment_request(room_id, event_id).await?;
        let payees: HashMap<String, HashSet<String>> = self.load(PAYEES_KEY).await?;
        Ok(trust(payees.get(&sender), &targets(&request)))
    }

    /// Traegt ein, dass dieses Konto fuer `users` bezahlt hat, zu gleichen Teilen.
    pub async fn add_expense(
        &self,
        room_id: &str,
        cents: u32,
        purpose: &str,
        users: &[String],
    ) -> Result<(), CoreError> {
        if users.is_empty() {
            return Err(CoreError::InvalidAmount);
        }
        let content = Content::Expense {
            cents,
            purpose: one_line(purpose, MAX_PURPOSE),
            shares: split(cents, users),
        };
        self.send_payment(room_id, content).await
    }

    /// Traegt ein, dass jemand seine Schulden bei diesem Konto bezahlt hat,
    /// zum Beispiel bar. Das kann nur, wer das Geld bekommen hat.
    pub async fn settle_debt(
        &self,
        room_id: &str,
        from: &str,
        cents: u32,
    ) -> Result<(), CoreError> {
        let content = Content::Received {
            request: None,
            from: from.to_owned(),
            cents,
            ledger: true,
        };
        self.send_payment(room_id, content).await
    }

    /// Die Gruppenkasse eines Raums. Liest den Verlauf so weit zurueck, wie
    /// Eintraege reichen koennen, und merkt sich das Ergebnis.
    pub async fn ledger(&self, room_id: &str) -> Result<Ledger, CoreError> {
        let room = self.room(room_id)?;
        let (entries, unreadable) = self.read_ledger(&room).await?;
        let entries = without_repeats(&entries);
        let balances = balances(&entries);
        let mut people = Vec::new();
        for (user, cents) in &balances {
            people.push(LedgerPerson {
                name: member_name(&room, user).await,
                user_id: user.clone(),
                cents: *cents,
            });
        }
        people.sort_by_key(|p| std::cmp::Reverse(p.cents));
        Ok(Ledger {
            entries: entries.into_iter().filter_map(to_entry).collect(),
            transfers: settle(&balances),
            people,
            unreadable,
        })
    }

    /// Wer im Raum oder eingeladen ist, das eigene Konto zuerst.
    pub async fn members(&self, room_id: &str) -> Result<Vec<Member>, CoreError> {
        let room = self.room(room_id)?;
        let own = self.own_id()?;
        let mut members: Vec<Member> = room
            .members(RoomMemberships::ACTIVE)
            .await
            .map_err(CoreError::other)?
            .iter()
            .map(|m| Member {
                user_id: m.user_id().to_string(),
                name: m.name().to_owned(),
                is_own: m.user_id().as_str() == own,
            })
            .collect();
        members.sort_by_key(|m| (!m.is_own, m.name.to_lowercase()));
        Ok(members)
    }

    fn own_id(&self) -> Result<String, CoreError> {
        let id = self.client.user_id().ok_or(CoreError::InvalidSession)?;
        Ok(id.to_string())
    }

    /// Kennung, Absender und Inhalt einer Zahlungsanfrage im geladenen Verlauf.
    async fn payment_request(
        &self,
        room_id: &str,
        event_id: &str,
    ) -> Result<(OwnedEventId, String, Content), CoreError> {
        let id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let item = self
            .timeline(room_id)
            .await?
            .item_by_event_id(&id)
            .await
            .ok_or(CoreError::MessageNotFound)?;
        match item.original_json().and_then(parse_event) {
            Some(Envelope {
                content: content @ Content::Request { .. },
                ..
            }) => Ok((id, item.sender().to_string(), content)),
            _ => Err(CoreError::MessageNotFound),
        }
    }

    async fn send_payment(&self, room_id: &str, content: Content) -> Result<(), CoreError> {
        let room = self.room(room_id)?;
        if !room.encryption_state().is_encrypted() {
            return Err(CoreError::PaymentNotEncrypted);
        }
        if !content.is_valid() {
            return Err(CoreError::InvalidAmount);
        }
        let people = match &content {
            Content::Request { to, .. } => vec![to.as_str()],
            Content::Expense { shares, .. } => shares.iter().map(|s| s.user.as_str()).collect(),
            _ => Vec::new(),
        };
        for user in people {
            let user = UserId::parse(user).map_err(|_| CoreError::InvalidUserId)?;
            let member = room.get_member(&user).await.map_err(CoreError::other)?;
            if member.is_none() {
                return Err(CoreError::InvalidUserId);
            }
        }
        // Ohne die ganze Kasse zu kennen, liesse sich ihr Anfang nicht nennen.
        let since = if content.in_ledger() {
            let (entries, _) = self.read_ledger(&room).await?;
            entries
                .last()
                .map(|e| e.since.clone().unwrap_or_else(|| e.event_id.clone()))
        } else {
            None
        };
        let body = content.fallback();
        let envelope = Envelope {
            v: 1,
            since,
            content,
        };
        let raw = Raw::new(&json!({ "msgtype": "m.text", "body": body, FIELD: envelope }))
            .map_err(CoreError::other)?;
        room.send_queue()
            .send_raw(raw.cast_unchecked(), "m.room.message".to_owned())
            .await
            .map_err(CoreError::other)?;
        Ok(())
    }

    /// Eintraege der Kasse, neueste zuerst, und wie viele Nachrichten in dem
    /// Zeitraum nicht lesbar waren.
    async fn read_ledger(&self, room: &Room) -> Result<(Vec<Booked>, u32), CoreError> {
        let mut caches = self.ledgers.lock().await;
        let id: OwnedRoomId = room.room_id().to_owned();
        let cache = caches.get(&id).cloned().unwrap_or_default();
        let (cache, unreadable) = match extend_ledger(room, &cache).await? {
            Some(result) => result,
            // Ein neuer Eintrag verweist auf einen aelteren Anfang als bekannt.
            None => extend_ledger(room, &LedgerCache::default())
                .await?
                .unwrap_or_default(),
        };
        let entries = cache.entries.clone();
        if unreadable == 0 {
            caches.insert(id, cache);
        } else {
            // Fehlende Schluessel koennen noch kommen: naechstes Mal alles lesen.
            caches.remove(&id);
        }
        Ok((entries, unreadable))
    }

    async fn load<T: DeserializeOwned + Default>(&self, key: &[u8]) -> Result<T, CoreError> {
        let value = self
            .client
            .state_store()
            .get_custom_value(key)
            .await
            .map_err(|_| CoreError::Store)?;
        Ok(value
            .and_then(|v| serde_json::from_slice(&v).ok())
            .unwrap_or_default())
    }

    async fn store(&self, key: &[u8], value: &impl Serialize) -> Result<(), CoreError> {
        let value = serde_json::to_vec(value).map_err(CoreError::other)?;
        self.client
            .state_store()
            .set_custom_value_no_read(key, value)
            .await
            .map_err(|_| CoreError::Store)
    }
}

/// Liest vom Neuesten rueckwaerts bis zu dem, was `known` schon enthaelt, sonst
/// bis zum Anfang der Kasse. Der Server liefert dabei auch, was die Ansicht
/// des Chats noch nicht geladen hat. `None`: `known` reicht nicht weit genug.
async fn extend_ledger(
    room: &Room,
    known: &LedgerCache,
) -> Result<Option<(LedgerCache, u32)>, CoreError> {
    let mut newest = None;
    let mut entries: Vec<Booked> = Vec::new();
    let mut redacted = HashSet::new();
    let mut unreadable = 0;
    // Genannte Anfaenge, an denen das Lesen noch nicht vorbeigekommen ist.
    let mut wanted: HashSet<OwnedEventId> = HashSet::new();
    let mut from: Option<String> = None;
    let mut reached_known = false;
    'pages: loop {
        let mut options = MessagesOptions::backward().from(from.as_deref());
        options.limit = UInt::from(100u32);
        let page = room.messages(options).await.map_err(CoreError::other)?;
        for event in &page.chunk {
            let Some(event_id) = event.event_id().map(ToOwned::to_owned) else {
                continue;
            };
            if known.newest.as_ref() == Some(&event_id) {
                reached_known = true;
                break 'pages;
            }
            newest.get_or_insert_with(|| event_id.clone());
            wanted.remove(&event_id);
            match inspect(event.raw()) {
                Found::Entry(entry) => {
                    if let Some(since) = &entry.since {
                        wanted.insert(since.clone());
                    }
                    entries.push(*entry);
                }
                Found::Redaction(id) => {
                    redacted.insert(id);
                }
                Found::Unreadable => unreadable += 1,
                Found::Other => {}
            }
            if !entries.is_empty() && wanted.is_empty() {
                break 'pages;
            }
        }
        match page.end {
            Some(end) if !page.chunk.is_empty() && from.as_ref() != Some(&end) => from = Some(end),
            _ => break,
        }
    }
    if reached_known {
        let covered = |id: &OwnedEventId| {
            known
                .entries
                .iter()
                .any(|e| e.event_id == *id || e.since.as_ref() == Some(id))
        };
        if !wanted.iter().all(covered) {
            return Ok(None);
        }
        entries.extend(known.entries.iter().cloned());
        newest = newest.or_else(|| known.newest.clone());
    }
    entries.retain(|e| !redacted.contains(&e.event_id));
    Ok(Some((LedgerCache { newest, entries }, unreadable)))
}

fn redacts<T>(raw: &Raw<T>) -> Option<OwnedEventId> {
    #[derive(Deserialize)]
    struct Target {
        redacts: OwnedEventId,
    }
    // Je nach Raumversion steht die Kennung aussen oder im Inhalt.
    raw.get_field("redacts").ok().flatten().or_else(|| {
        let target: Target = raw.get_field("content").ok().flatten()?;
        Some(target.redacts)
    })
}

fn to_entry(entry: &Booked) -> Option<LedgerEntry> {
    let (kind, cents, purpose, peer, shares) = match entry.content.clone() {
        Content::Expense {
            cents,
            purpose,
            shares,
        } => (
            PaymentKind::Expense,
            cents,
            one_line(&purpose, MAX_PURPOSE),
            None,
            to_shares(shares),
        ),
        Content::Received { from, cents, .. } => (
            PaymentKind::Received,
            cents,
            String::new(),
            Some(from),
            Vec::new(),
        ),
        _ => return None,
    };
    Some(LedgerEntry {
        event_id: entry.event_id.to_string(),
        kind,
        sender: entry.sender.clone(),
        timestamp_ms: entry.timestamp_ms,
        cents,
        purpose,
        peer,
        shares,
    })
}

async fn member_name(room: &Room, user: &str) -> String {
    let Ok(id) = UserId::parse(user) else {
        return user.to_owned();
    };
    match room.get_member_no_sync(&id).await {
        Ok(Some(member)) => member.name().to_owned(),
        _ => id.localpart().to_owned(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Beispiel-IBAN aus der Norm, keinem Konto zugeordnet.
    const IBAN: &str = "DE89370400440532013000";

    fn booked(id: &str, sender: &str, content: Content) -> Booked {
        Booked {
            event_id: EventId::parse(format!("${id}:matrix.test")).unwrap(),
            sender: sender.to_owned(),
            timestamp_ms: 0,
            since: None,
            content,
        }
    }

    fn expense(cents: u32, users: &[&str]) -> Content {
        let users: Vec<String> = users.iter().map(|u| (*u).to_owned()).collect();
        Content::Expense {
            cents,
            purpose: String::new(),
            shares: split(cents, &users),
        }
    }

    fn received(request: Option<&str>, from: &str, cents: u32) -> Content {
        Content::Received {
            request: request.map(|r| EventId::parse(format!("${r}:matrix.test")).unwrap()),
            from: from.to_owned(),
            cents,
            ledger: true,
        }
    }

    #[test]
    fn iban_wird_geprueft() {
        assert_eq!(check_iban("de89 3704 0044 0532 0130 00").unwrap(), IBAN);
        assert!(check_iban("DE89370400440532013001").is_err());
        assert!(check_iban("DE8937040044053201300").is_err());
        assert!(check_iban("").is_err());
        assert!(check_iban("ÄÖ89370400440532013000").is_err());
        assert_eq!(spaced(IBAN), "DE89 3704 0044 0532 0130 00");
    }

    #[test]
    fn qr_code_folgt_der_norm() {
        let code = transfer_code("Anna Müller", IBAN, 1250, "Pizza").unwrap();
        assert_eq!(
            code,
            "BCD\n002\n1\nSCT\n\nAnna Müller\nDE89370400440532013000\nEUR12.50\n\n\nPizza"
        );
        // Ein Umbruch darf kein anderes Feld fuellen.
        let tricky = transfer_code("Anna\nDE00", IBAN, 5, "a\nb").unwrap();
        assert_eq!(tricky.lines().nth(5), Some("Anna DE00"));
        assert_eq!(tricky.lines().nth(7), Some("EUR0.05"));
        assert_eq!(tricky.lines().last(), Some("a b"));
        let long = transfer_code(&"ä".repeat(90), IBAN, 1, &"ü".repeat(200)).unwrap();
        assert!(long.len() <= MAX_CODE);
        // Schweiz: ohne BIC nicht erlaubt.
        assert_eq!(transfer_code("Urs", "CH9300762011623852957", 1, "x"), None);
    }

    #[test]
    fn nur_bekannte_anbieter_als_link() {
        let url = |link: &str| pay_link(link, Some(1250)).map(|l| l.url).ok();
        let paypal = Some("https://paypal.me/anna/12.50EUR".to_owned());
        assert_eq!(url("paypal.me/anna"), paypal);
        assert_eq!(url("https://www.paypal.com/paypalme/anna/99"), paypal);
        assert_eq!(
            url("https://share.weropay.eu/p/1/s/AbC-1?a=1&c=EUR"),
            Some("https://share.weropay.eu/p/1/s/AbC-1?a=1250&c=EUR".to_owned())
        );
        for bad in [
            "https://paypal.me.boese.example/anna",
            "https://paypal.me@boese.example/anna",
            "http://paypal.me/anna",
            "https://www.paypal.com/signin",
            "https://paypal.me/",
            "https://share.weropay.eu/../x",
            "javascript:alert(1)",
            "",
        ] {
            assert_eq!(url(bad), None, "{bad}");
        }
    }

    #[test]
    fn betraege_auf_deutsch() {
        assert_eq!(euros(5), "0,05 €");
        assert_eq!(euros(123_456_789), "1.234.567,89 €");
    }

    #[test]
    fn teilen_verliert_keinen_cent() {
        let users: Vec<String> = ["a", "b", "c"].map(String::from).to_vec();
        let cents: Vec<u32> = split(1000, &users).iter().map(|s| s.cents).collect();
        assert_eq!(cents, [334, 333, 333]);
        assert!(expense(1000, &["a", "b", "c"]).is_valid());
    }

    #[test]
    fn ungueltiges_wird_verworfen() {
        assert!(!expense(0, &["a"]).is_valid());
        assert!(!expense(MAX_CENTS + 1, &["a"]).is_valid());
        let mut wrong = expense(1000, &["a", "b"]);
        if let Content::Expense { shares, .. } = &mut wrong {
            shares[0].cents = 1;
        }
        assert!(!wrong.is_valid());
        assert!(!expense(1000, &["a", "a"]).is_valid());
    }

    #[test]
    fn kasse_geht_auf() {
        // Neueste zuerst, wie gelesen.
        let entries = vec![
            booked("4", "a", received(Some("r"), "c", 100)),
            booked("3", "a", received(Some("r"), "c", 100)),
            booked("2", "b", expense(300, &["a", "b", "c"])),
            booked("1", "a", expense(900, &["a", "b", "c"])),
        ];
        let entries = without_repeats(&entries);
        assert_eq!(entries.len(), 3, "dieselbe Anfrage zaehlt einmal");
        let balances = balances(&entries);
        assert_eq!(balances.values().sum::<i64>(), 0);
        assert_eq!(balances["a"], 400);
        assert_eq!(balances["b"], -100);
        assert_eq!(balances["c"], -300);
        let transfers: Vec<_> = settle(&balances)
            .into_iter()
            .map(|t| (t.from, t.to, t.cents))
            .collect();
        assert_eq!(
            transfers,
            [
                ("c".to_owned(), "a".to_owned(), 300),
                ("b".to_owned(), "a".to_owned(), 100)
            ]
        );
    }

    #[test]
    fn andere_bankverbindung_faellt_auf() {
        let known = HashSet::from([IBAN.to_owned()]);
        let same = [IBAN.to_owned()];
        let other = ["DE02120300000000202051".to_owned()];
        assert_eq!(trust(None, &same), PayeeTrust::New);
        assert_eq!(trust(Some(&known), &same), PayeeTrust::Known);
        assert_eq!(trust(Some(&known), &other), PayeeTrust::Changed);
    }

    #[test]
    fn kurztext_nennt_keine_iban() {
        let content = Content::Request {
            to: "@bert:matrix.test".to_owned(),
            cents: 1250,
            purpose: "Pizza".to_owned(),
            name: Some("Anna".to_owned()),
            iban: Some(IBAN.to_owned()),
            links: vec![],
            ledger: false,
        };
        assert_eq!(content.short(), "Zahlungsanfrage: 12,50 € für Pizza");
        assert!(content.fallback().contains("DE89 3704"));
    }
}
