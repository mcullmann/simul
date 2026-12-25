//! Gemeinsames im privaten Chat: kleine Programme, versiegelte Briefe und
//! Zeitkapseln, zusammen schauen und hoeren.
//!
//! Eine Karte ist eine gewoehnliche Nachricht mit einem eigenen Feld. Was die
//! Beteiligten damit tun, sind Zuege: eigene Ereignisse, die auf die Karte
//! verweisen und im Verlauf nicht erscheinen. Aus Karte und Zuegen in fester
//! Reihenfolge errechnet jedes Geraet denselben Stand; einen Schiedsrichter gibt
//! es nicht. In verschluesselten Chats sieht der Server, dass es Zuege zu einer
//! Nachricht gibt, aber weder deren Art noch deren Inhalt.
//!
//! Hat eine Karte `opens_ms`, bleibt ihr Inhalt samt Zuegen bis dahin
//! verborgen. Der Kern gibt ihn vorher nicht heraus. Er liegt aber schon auf den
//! Geraeten aller Beteiligten: Ein veraenderter Client koennte ihn frueher
//! zeigen.

use std::{
    collections::HashMap,
    sync::{Arc, Mutex as SyncMutex},
};

use futures_util::Stream;
use matrix_sdk::{
    event_handler::RawEvent,
    notification_settings::RoomNotificationMode,
    room::{IncludeRelations, MessagesOptions, RelationsOptions},
    ruma::{
        api::Direction,
        events::{relation::RelationType, AnySyncMessageLikeEvent, AnySyncTimelineEvent},
        serde::Raw,
        EventId, MilliSecondsSinceUnixEpoch, OwnedEventId, OwnedRoomId, OwnedUserId, TransactionId,
        UInt,
    },
    Client, Room,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::sync::broadcast;

use super::{area, vanish, Account, CoreError, Hint};

const FIELD: &str = "app.simul.together";
const MOVE_EVENT: &str = "app.simul.move";
const MAX_KIND: usize = 40;
const MAX_TITLE: usize = 120;
const MAX_TEXT: usize = 4000;
const MAX_NOTE: usize = 160;
const MAX_NOTIFIED: usize = 50;
/// So viele Zuege einer Karte liest dieses Geraet hoechstens.
const MAX_MOVES: usize = 5000;
/// Seiten zu je 100 Ereignissen.
const MAX_HISTORY_PAGES: usize = 20;
/// Das Jahr 2100 in Millisekunden.
const MAX_OPENS: u64 = 4_102_444_800_000;
/// Aelteres meldet niemand mehr, etwa nach einem langen Urlaub.
const MAX_NOTE_AGE_MS: u64 = 24 * 60 * 60 * 1000;

/// Eine Karte, an der alle im Chat gemeinsam etwas tun.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Together {
    /// Welches Programm sie versteht.
    pub kind: String,
    pub title: String,
    /// JSON-Objekt. `None`, solange die Karte versiegelt ist.
    pub data: Option<String>,
    /// Vorher bleibt der Inhalt verborgen.
    pub opens_ms: Option<u64>,
}

/// Ein Zug zu einer Karte.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Move {
    /// Vom Absender vergeben, um den eigenen Zug wiederzuerkennen.
    pub id: String,
    pub sender: String,
    /// Zeit des Servers, vor dem Senden die dieses Geraets.
    pub at_ms: u64,
    /// JSON-Objekt. `None`, solange die Karte versiegelt ist.
    pub data: Option<String>,
    /// Beim Server angekommen. Erst dann steht seine Reihenfolge fest.
    pub sent: bool,
}

/// Alle Zuege einer Karte, soweit bekannt.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Moves {
    pub moves: Vec<Move>,
    /// Der Server hat alles geliefert. Sonst kann noch etwas fehlen.
    pub complete: bool,
    /// Zuege, fuer die dieses Geraet keinen Schluessel hat.
    pub unreadable: u32,
}

/// Ein Brief oder eine Zeitkapsel, mit dem Ort, an dem sie steht.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Letter {
    pub room_id: String,
    pub event_id: String,
    pub sender: String,
    pub is_own: bool,
    pub sent_ms: u64,
    pub card: Together,
}

#[derive(Serialize, Deserialize)]
struct Envelope {
    v: u32,
    kind: String,
    title: String,
    /// JSON als Text: Matrix erlaubt in Ereignissen keine Kommazahlen.
    data: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    opens_ms: Option<u64>,
}

#[derive(Serialize, Deserialize)]
struct MoveContent {
    v: u32,
    id: String,
    data: String,
    /// Wer davon eine Meldung bekommen soll, etwa weil er am Zug ist.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    notify: Vec<OwnedUserId>,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    note: String,
}

#[derive(Deserialize)]
struct Incoming {
    #[serde(rename = "type")]
    kind: String,
    event_id: OwnedEventId,
    sender: OwnedUserId,
    origin_server_ts: UInt,
    content: Value,
}

impl Incoming {
    fn read(json: &str) -> Option<Self> {
        serde_json::from_str(json).ok()
    }

    /// Die Karte, zu der das Ereignis gehoert.
    fn card(&self) -> Option<OwnedEventId> {
        let relation = self.content.get("m.relates_to")?;
        (relation.get("rel_type")? == "m.reference").then_some(())?;
        EventId::parse(relation.get("event_id")?.as_str()?).ok()
    }

    fn content(&self) -> Option<MoveContent> {
        (self.kind == MOVE_EVENT).then_some(())?;
        let content = MoveContent::deserialize(&self.content).ok()?;
        (content.v == 1 && !content.id.is_empty() && area::valid_data(&content.data))
            .then_some(content)
    }
}

fn now_ms() -> u64 {
    MilliSecondsSinceUnixEpoch::now().get().into()
}

fn one_line(text: &str, max: usize) -> String {
    let line = text.split_whitespace().collect::<Vec<_>>().join(" ");
    line.chars().take(max).collect()
}

fn parse<T>(content: &Raw<T>, now: u64) -> Option<Together> {
    let envelope: Envelope = content.get_field(FIELD).ok()??;
    let title = one_line(&envelope.title, MAX_TITLE);
    let valid = envelope.v == 1
        && area::valid_name(&envelope.kind, MAX_KIND)
        && !title.is_empty()
        && area::valid_data(&envelope.data)
        && envelope.opens_ms.is_none_or(|ms| ms <= MAX_OPENS);
    let sealed = envelope.opens_ms.is_some_and(|ms| ms > now);
    valid.then(|| Together {
        kind: envelope.kind,
        title,
        data: (!sealed).then_some(envelope.data),
        opens_ms: envelope.opens_ms,
    })
}

/// Die Karte in einem Ereignis. Bearbeiten laesst sie sich nicht.
pub(super) fn describe<T>(event: &Raw<T>) -> Option<Together> {
    parse(&event.get_field::<Raw<Value>>("content").ok()??, now_ms())
}

pub(super) fn short_text<T>(event: &Raw<T>) -> Option<String> {
    describe(event).map(|card| card.title)
}

/// Wie [`short_text`], fuer den Inhalt einer noch nicht gesendeten Nachricht.
pub(super) fn short_text_of_content<T>(content: &Raw<T>) -> Option<String> {
    parse(content, now_ms()).map(|card| card.title)
}

type CardKey = (OwnedRoomId, OwnedEventId);

/// Die Zuege einer Karte, die gerade jemand ansieht.
#[derive(Default)]
struct Book {
    /// Mit der Kennung des Ereignisses. Sie entscheidet bei gleicher Zeit.
    sent: Vec<(OwnedEventId, Move)>,
    waiting: Vec<Move>,
    complete: bool,
    unreadable: u32,
}

impl Book {
    fn add(&mut self, event_id: OwnedEventId, new: Move, own: bool) {
        if own {
            self.waiting.retain(|m| m.id != new.id);
        }
        if self.sent.len() >= MAX_MOVES || self.sent.iter().any(|(id, _)| *id == event_id) {
            return;
        }
        let key = |id: &OwnedEventId, m: &Move| (m.at_ms, id.clone());
        let place = self
            .sent
            .partition_point(|(id, m)| key(id, m) < key(&event_id, &new));
        self.sent.insert(place, (event_id, new));
    }

    fn moves(&self, opens_ms: Option<u64>, now: u64, blocked: &[String]) -> Moves {
        let sealed = opens_ms.is_some_and(|ms| ms > now);
        let moves = self
            .sent
            .iter()
            .map(|(_, m)| m)
            // Was nach dem Oeffnen kommt, war nicht in der Kapsel.
            .filter(|m| opens_ms.is_none_or(|ms| m.at_ms < ms))
            .chain(&self.waiting)
            .filter(|m| !blocked.contains(&m.sender))
            .cloned()
            .map(|m| Move {
                data: m.data.filter(|_| !sealed),
                ..m
            })
            .collect();
        Moves {
            moves,
            complete: self.complete,
            unreadable: self.unreadable,
        }
    }
}

/// Was sich an den Zuegen einer Karte getan hat.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MoveChange {
    /// Es gibt etwas Neues zu zeigen.
    New,
    /// Etwas fehlt, vielleicht kommt es mit [`Account::load_moves`].
    Missing,
}

#[derive(Clone)]
pub(super) struct Table {
    books: Arc<SyncMutex<HashMap<CardKey, Book>>>,
    changed: broadcast::Sender<(CardKey, MoveChange)>,
}

impl Table {
    pub(super) fn start(client: &Client, hints: broadcast::Sender<Hint>) -> Self {
        let table = Self {
            books: Default::default(),
            changed: broadcast::channel(64).0,
        };
        let handler = table.clone();
        client.add_event_handler(
            // Zuege haben keinen eigenen Typ im SDK.
            move |_: AnySyncMessageLikeEvent, raw: RawEvent, room: Room| {
                let (table, hints) = (handler.clone(), hints.clone());
                async move {
                    let Some(event) = Incoming::read(raw.get()) else {
                        return;
                    };
                    if let Some(content) = table.receive(&room, &event) {
                        if let Some(hint) = to_hint(&room, &event, content).await {
                            let _ = hints.send(hint);
                        }
                    }
                }
            },
        );
        table
    }

    /// Traegt ein Ereignis ein, wenn es ein Zug ist.
    fn receive(&self, room: &Room, event: &Incoming) -> Option<MoveContent> {
        let locked = event.kind == "m.room.encrypted";
        if event.kind != MOVE_EVENT && !locked {
            return None;
        }
        let key = (room.room_id().to_owned(), event.card()?);
        let content = event.content();
        let change = {
            let mut books = self.books.lock().unwrap();
            let book = books.get_mut(&key);
            match (book, &content) {
                (Some(_), None) if locked => Some(MoveChange::Missing),
                (Some(book), Some(content)) => {
                    let own = room.own_user_id() == event.sender;
                    book.add(event.event_id.clone(), to_move(event, content), own);
                    Some(MoveChange::New)
                }
                _ => None,
            }
        };
        if let Some(change) = change {
            let _ = self.changed.send((key, change));
        }
        content
    }

    fn change(&self, key: &CardKey, edit: impl FnOnce(&mut Book)) {
        edit(self.books.lock().unwrap().entry(key.clone()).or_default());
        let _ = self.changed.send((key.clone(), MoveChange::New));
    }
}

fn to_move(event: &Incoming, content: &MoveContent) -> Move {
    Move {
        id: content.id.clone(),
        sender: event.sender.to_string(),
        at_ms: event.origin_server_ts.into(),
        data: Some(content.data.clone()),
        sent: true,
    }
}

/// Die Meldung zu einem Zug, wenn er dieses Konto angeht.
async fn to_hint(room: &Room, event: &Incoming, content: MoveContent) -> Option<Hint> {
    let own = room.own_user_id();
    let note = one_line(&content.note, MAX_NOTE);
    let fresh = now_ms().saturating_sub(event.origin_server_ts.into()) <= MAX_NOTE_AGE_MS;
    if note.is_empty()
        || !fresh
        || event.sender == own
        || !content.notify.iter().take(MAX_NOTIFIED).any(|u| u == own)
        || area::is_area(room)
        || room.client().is_user_ignored(&event.sender).await
    {
        return None;
    }
    let settings = room.client().notification_settings().await;
    let mode = settings
        .get_user_defined_room_notification_mode(room.room_id())
        .await;
    if mode == Some(RoomNotificationMode::Mute) {
        return None;
    }
    let member = room.get_member_no_sync(&event.sender).await.ok().flatten();
    Some(Hint {
        room_id: room.room_id().to_string(),
        room_name: match room.display_name().await {
            Ok(name) => name.to_string(),
            Err(_) => room.room_id().to_string(),
        },
        sender_name: match member {
            Some(member) => member.name().to_owned(),
            None => event.sender.localpart().to_owned(),
        },
        body: Some(note),
        is_invite: false,
        area: None,
    })
}

impl Account {
    /// Stellt eine Karte in den Chat. `text` lesen Clients, die sie nicht kennen;
    /// bei versiegelten Karten darf er den Inhalt nicht verraten.
    pub async fn start_together(
        &self,
        room_id: &str,
        card: Together,
        text: &str,
    ) -> Result<(), CoreError> {
        if area::is_area(&*self.room(room_id)?) {
            return Err(CoreError::RoomNotFound);
        }
        let envelope = Envelope {
            v: 1,
            kind: card.kind,
            title: one_line(&card.title, MAX_TITLE),
            data: card.data.unwrap_or_default(),
            opens_ms: card.opens_ms,
        };
        let body: String = text.trim().chars().take(MAX_TEXT).collect();
        let content = json!({ "msgtype": "m.text", "body": body, FIELD: envelope });
        let raw = Raw::new(&content).map_err(CoreError::other)?;
        if body.is_empty() || parse(&raw, u64::MAX).is_none() {
            return Err(CoreError::InvalidCard);
        }
        self.send_raw_message(room_id, &content).await
    }

    /// Eine Karte mit dem Inhalt, der jetzt sichtbar sein darf.
    pub async fn together(&self, room_id: &str, event_id: &str) -> Result<Together, CoreError> {
        let event_id = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        let event = self
            .room(room_id)?
            .load_or_fetch_event(&event_id, None)
            .await
            .map_err(|_| CoreError::MessageNotFound)?;
        describe(event.raw()).ok_or(CoreError::MessageNotFound)
    }

    /// Fuegt einer Karte einen Zug hinzu und liefert seine Kennung. Ohne Netz
    /// wartet er in der Sende-Warteschlange. Mit `note` erfahren `notify` davon.
    pub async fn send_move(
        &self,
        room_id: &str,
        event_id: &str,
        data: &str,
        notify: &[String],
        note: &str,
    ) -> Result<String, CoreError> {
        let room = self.room(room_id)?;
        let card = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        if !area::valid_data(data) {
            return Err(CoreError::InvalidCard);
        }
        let notify = notify
            .iter()
            .take(MAX_NOTIFIED)
            .map(|user| OwnedUserId::try_from(user.as_str()))
            .collect::<Result<Vec<_>, _>>()
            .map_err(|_| CoreError::InvalidUserId)?;
        let id = TransactionId::new().to_string();
        let content = MoveContent {
            v: 1,
            id: id.clone(),
            data: data.to_owned(),
            notify,
            note: one_line(note, MAX_NOTE),
        };
        let mut content = serde_json::to_value(content).map_err(CoreError::other)?;
        // Der Verweis bleibt fuer den Server lesbar, sonst faende niemand
        // spaeter alle Zuege.
        content["m.relates_to"] = json!({ "rel_type": "m.reference", "event_id": card });
        let raw = Raw::new(&content).map_err(CoreError::other)?;
        let key = (room.room_id().to_owned(), card);
        let waiting = Move {
            id: id.clone(),
            sender: room.own_user_id().to_string(),
            at_ms: now_ms(),
            data: Some(data.to_owned()),
            sent: false,
        };
        // Vor dem Senden: Der Zug kaeme sonst womoeglich zuerst zurueck.
        self.table.change(&key, |book| book.waiting.push(waiting));
        let sent = room
            .send_queue()
            .send_raw(raw.cast_unchecked(), MOVE_EVENT.to_owned())
            .await;
        if let Err(error) = sent {
            self.table
                .change(&key, |book| book.waiting.retain(|m| m.id != id));
            return Err(CoreError::other(error));
        }
        Ok(id)
    }

    /// Die bekannten Zuege einer Karte in der Reihenfolge, die fuer alle gilt.
    pub async fn moves(&self, room_id: &str, event_id: &str) -> Result<Moves, CoreError> {
        let key = self.card_key(room_id, event_id)?;
        let opens_ms = self.together(room_id, event_id).await?.opens_ms;
        let blocked: Vec<String> = self
            .client
            .subscribe_to_ignore_user_list_changes()
            .get()
            .iter()
            .map(ToString::to_string)
            .collect();
        let mut books = self.table.books.lock().unwrap();
        let book = books.entry(key).or_default();
        Ok(book.moves(opens_ms, now_ms(), &blocked))
    }

    /// Liest, was auf diesem Geraet liegt. Geht ohne Netz.
    pub async fn load_stored_moves(&self, room_id: &str, event_id: &str) -> Result<(), CoreError> {
        let key = self.card_key(room_id, event_id)?;
        let room = self.room(room_id)?;
        let events = self.stored_events(&room).await?;
        self.enter(&room, &key, events.iter());
        Ok(())
    }

    /// Holt alle Zuege einer Karte vom Server.
    pub async fn load_moves(&self, room_id: &str, event_id: &str) -> Result<(), CoreError> {
        let key = self.card_key(room_id, event_id)?;
        let room = self.room(room_id)?;
        let (mut from, mut unreadable, mut count) = (None::<String>, 0, 0);
        loop {
            // Ohne die Art zu nennen: Verschluesselt kennt der Server sie nicht.
            let options = RelationsOptions {
                from: from.clone(),
                dir: Direction::Forward,
                limit: Some(UInt::from(100u8)),
                include_relations: IncludeRelations::RelationsOfType(RelationType::Reference),
                ..Default::default()
            };
            let page = room
                .relations(key.1.clone(), options)
                .await
                .map_err(CoreError::other)?;
            if page.chunk.is_empty() && from.is_none() {
                unreadable = self.load_history(&room, &key).await?;
            }
            count += page.chunk.len();
            unreadable += self.enter(&room, &key, page.chunk.iter().map(|e| e.raw()));
            from = page.next_batch_token;
            if from.is_none() || page.chunk.is_empty() || count >= MAX_MOVES {
                break;
            }
        }
        self.table.change(&key, |book| {
            book.complete = true;
            book.unreadable = unreadable;
        });
        Ok(())
    }

    /// Liest den Verlauf bis zur Karte zurueck und zaehlt, was unlesbar ist.
    /// Conduit blaettert Verweise nicht richtig und liefert vorwaerts gar keine;
    /// anderswo heisst eine leere Antwort meist, dass die Karte neu ist.
    async fn load_history(&self, room: &Room, key: &CardKey) -> Result<u32, CoreError> {
        let (mut from, mut unreadable) = (None::<String>, 0);
        for _ in 0..MAX_HISTORY_PAGES {
            let mut options = MessagesOptions::backward().from(from.as_deref());
            options.limit = UInt::from(100u8);
            let page = room.messages(options).await.map_err(CoreError::other)?;
            unreadable += self.enter(room, key, page.chunk.iter().map(|e| e.raw()));
            let reached = page.chunk.iter().any(|e| e.event_id() == Some(&key.1));
            from = page.end;
            if reached || from.is_none() || page.chunk.is_empty() {
                break;
            }
        }
        Ok(unreadable)
    }

    /// Traegt gelesene Ereignisse ein und zaehlt, was unlesbar ist.
    fn enter<'a>(
        &self,
        room: &Room,
        key: &CardKey,
        events: impl Iterator<Item = &'a Raw<AnySyncTimelineEvent>>,
    ) -> u32 {
        let mut unreadable = 0;
        let mut books = self.table.books.lock().unwrap();
        let book = books.entry(key.clone()).or_default();
        for event in events {
            // Nur grob, bevor jedes Ereignis des Raums gelesen wird.
            let json = event.json().get();
            if !json.contains(key.1.as_str()) {
                continue;
            }
            let Some(event) = Incoming::read(json) else {
                continue;
            };
            if event.card().as_ref() != Some(&key.1) {
                continue;
            }
            if let Some(content) = event.content() {
                let own = room.own_user_id() == event.sender;
                book.add(event.event_id.clone(), to_move(&event, &content), own);
            } else if event.kind == "m.room.encrypted" {
                unreadable += 1;
            }
        }
        unreadable
    }

    /// Meldet Aenderungen an den Zuegen einer Karte.
    pub fn move_updates(
        &self,
        room_id: &str,
        event_id: &str,
    ) -> Result<impl Stream<Item = MoveChange> + use<>, CoreError> {
        use broadcast::error::RecvError;
        let key = self.card_key(room_id, event_id)?;
        let receivers = (
            self.table.changed.subscribe(),
            self.client.subscribe_to_all_room_updates(),
        );
        Ok(futures_util::stream::unfold(
            (receivers, key),
            |((mut changed, mut rooms), key)| async move {
                loop {
                    let change = tokio::select! {
                        change = changed.recv() => match change {
                            Ok((of, change)) if of == key => change,
                            Ok(_) => continue,
                            Err(RecvError::Lagged(_)) => MoveChange::New,
                            Err(RecvError::Closed) => return None,
                        },
                        // Nach einer Unterbrechung laesst der Server aus, was
                        // dazwischen lag.
                        update = rooms.recv() => match update {
                            Ok(all) if all.joined.get(&key.0).is_some_and(|r| r.timeline.limited) => {
                                MoveChange::Missing
                            }
                            Ok(_) => continue,
                            Err(RecvError::Lagged(_)) => MoveChange::Missing,
                            Err(RecvError::Closed) => return None,
                        },
                    };
                    return Some((change, ((changed, rooms), key)));
                }
            },
        ))
    }

    /// Alle Briefe und Zeitkapseln in den Nachrichten, die dieses Geraet geladen
    /// hat, auch geoeffnete. Was zuerst aufgeht, zuerst.
    pub async fn letters(&self) -> Vec<Letter> {
        let mut found = Vec::new();
        for room in self.client.joined_rooms() {
            if room.is_space() || area::is_area(&room) {
                continue;
            }
            // Ein unlesbarer Raum soll die uebrigen nicht kosten.
            let Ok(events) = self.stored_events(&room).await else {
                continue;
            };
            for raw in &events {
                if !raw.json().get().contains(FIELD) {
                    continue;
                }
                let (Some(card), Some(event)) = (describe(raw), Incoming::read(raw.json().get()))
                else {
                    continue;
                };
                let sent_ms: u64 = event.origin_server_ts.into();
                if vanish::expired(sent_ms, vanish::lifetime(&room), vanish::now_ms()) {
                    continue;
                }
                if card.opens_ms.is_none() || self.client.is_user_ignored(&event.sender).await {
                    continue;
                }
                found.push(Letter {
                    room_id: room.room_id().to_string(),
                    event_id: event.event_id.to_string(),
                    is_own: event.sender == room.own_user_id(),
                    sender: event.sender.to_string(),
                    sent_ms,
                    card,
                });
            }
        }
        found.sort_by_key(|l| l.card.opens_ms);
        found
    }

    fn card_key(&self, room_id: &str, event_id: &str) -> Result<CardKey, CoreError> {
        let room = self.room(room_id)?.room_id().to_owned();
        let card = EventId::parse(event_id).map_err(|_| CoreError::MessageNotFound)?;
        Ok((room, card))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn raw(field: Value) -> Raw<Value> {
        Raw::new(&json!({ "msgtype": "m.text", "body": "x", FIELD: field })).unwrap()
    }

    fn a_move(id: &str, at_ms: u64) -> Move {
        Move {
            id: id.to_owned(),
            sender: "@a:b".to_owned(),
            at_ms,
            data: Some("{}".to_owned()),
            sent: true,
        }
    }

    fn event_id(id: &str) -> OwnedEventId {
        EventId::parse(format!("${id}")).unwrap()
    }

    #[test]
    fn fremde_angaben_werden_geprueft() {
        let good = json!({ "v": 1, "kind": "vier", "title": " Vier\ngewinnt ", "data": "{}" });
        let card = parse(&raw(good.clone()), 0).unwrap();
        assert_eq!(card.title, "Vier gewinnt");
        for (key, value) in [
            ("v", json!(2)),
            ("kind", json!("Vier Gewinnt")),
            ("title", json!(" ")),
            ("data", json!("[]")),
            ("data", json!({})),
            ("opens_ms", json!(u64::MAX)),
            ("opens_ms", json!(-1)),
        ] {
            let mut bad = good.clone();
            bad[key] = value;
            assert_eq!(parse(&raw(bad), 0), None, "{key}");
        }
    }

    #[test]
    fn versiegeltes_bleibt_bis_zur_zeit_verborgen() {
        let field = json!({ "v": 1, "kind": "brief", "title": "Brief",
            "data": r#"{"text":"geheim"}"#, "opens_ms": 100 });
        assert_eq!(parse(&raw(field.clone()), 99).unwrap().data, None);
        assert!(parse(&raw(field), 100).unwrap().data.is_some());

        let mut book = Book::default();
        book.add(event_id("a"), a_move("a", 50), false);
        book.add(event_id("b"), a_move("b", 100), false);
        let sealed = book.moves(Some(100), 99, &[]).moves;
        assert_eq!((sealed.len(), sealed[0].data.as_ref()), (1, None));
        // Zu spaet gekommenes gehoert auch danach nicht dazu.
        let open = book.moves(Some(100), 100, &[]).moves;
        assert_eq!(open.len(), 1);
        assert!(open[0].data.is_some());
    }

    #[test]
    fn die_reihenfolge_haengt_nicht_von_der_ankunft_ab() {
        let all = [("b", 2), ("a", 2), ("c", 1)];
        let mut orders = Vec::new();
        for turn in 0..3 {
            let mut book = Book::default();
            for i in 0..3 {
                let (id, at) = all[(turn + i) % 3];
                book.add(event_id(id), a_move(id, at), false);
                book.add(event_id(id), a_move(id, at), false);
            }
            let moves = book.moves(None, 0, &[]).moves;
            orders.push(moves.into_iter().map(|m| m.id).collect::<Vec<_>>());
        }
        assert_eq!(orders, vec![vec!["c", "a", "b"]; 3]);
    }

    #[test]
    fn der_eigene_zug_zaehlt_nur_einmal() {
        let mut book = Book::default();
        book.waiting.push(Move {
            sent: false,
            ..a_move("x", 5)
        });
        // Dieselbe Kennung von jemand anderem raeumt nichts weg.
        book.add(event_id("fremd"), a_move("x", 1), false);
        assert_eq!(book.moves(None, 0, &[]).moves.len(), 2);
        book.add(event_id("eigen"), a_move("x", 6), true);
        let moves = book.moves(None, 0, &[]).moves;
        assert_eq!(moves.len(), 2);
        assert!(moves.iter().all(|m| m.sent));
        assert!(book.moves(None, 0, &["@a:b".to_owned()]).moves.is_empty());
    }
}
