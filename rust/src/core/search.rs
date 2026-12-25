//! Suche in Nachrichten. Sie laeuft nur auf dem Geraet, denn der Server kann
//! verschluesselte Nachrichten nicht lesen. Gefunden wird, was dieses Geraet
//! schon geladen hat und entschluesseln konnte.

use std::collections::HashMap;

use futures_util::{stream, StreamExt};
use matrix_sdk::{
    ruma::{
        events::{
            room::message::{MessageType, Relation},
            AnySyncMessageLikeEvent, AnySyncTimelineEvent, SyncMessageLikeEvent,
        },
        serde::Raw,
        OwnedEventId, OwnedUserId,
    },
    Room,
};
use matrix_sdk_base::event_cache::store::EventCacheStoreLockState;

use super::{area, helpers, meeting, payment, together, vanish, Account, CoreError, SearchHit};

/// Mehr Treffer liefert eine Suche nicht; die neuesten zaehlen.
const MAX_HITS: usize = 100;

/// Eine gespeicherte Nachricht, soweit die Suche sie braucht.
struct Stored {
    event_id: OwnedEventId,
    sender: OwnedUserId,
    timestamp_ms: u64,
    body: String,
    /// Bei einer Bearbeitung die urspruengliche Nachricht.
    replaces: Option<OwnedEventId>,
}

impl Account {
    /// Sucht in allen betretenen Raeumen ausser denen der Plugins, ohne auf Gross- und Kleinschreibung
    /// zu achten. Alle Woerter muessen vorkommen. Neueste Treffer zuerst.
    pub async fn search_messages(&self, query: &str) -> Result<Vec<SearchHit>, CoreError> {
        let words = words(query);
        if words.is_empty() {
            return Ok(Vec::new());
        }
        let rooms = self.client.joined_rooms();
        let blocked = self.client.subscribe_to_ignore_user_list_changes().get();
        let mut found: Vec<(Room, Stored)> = stream::iter(rooms)
            .filter(|room| std::future::ready(!room.is_space() && !area::is_area(room)))
            .map(|room| {
                let (words, blocked) = (&words, &blocked);
                async move {
                    // Ein unlesbarer Raum soll die uebrigen Treffer nicht kosten.
                    let stored = self.stored_messages(&room).await.unwrap_or_default();
                    let hits = latest_versions(stored)
                        .into_iter()
                        .filter(|m| !blocked.contains(&m.sender) && matches(&m.body, words));
                    hits.map(|m| (room.clone(), m)).collect::<Vec<_>>()
                }
            })
            .buffer_unordered(8)
            .flat_map(stream::iter)
            .collect()
            .await;
        found.sort_by_key(|(_, m)| std::cmp::Reverse(m.timestamp_ms));
        found.truncate(MAX_HITS);

        let mut hits = Vec::with_capacity(found.len());
        for (room, message) in found {
            let member = room
                .get_member_no_sync(&message.sender)
                .await
                .ok()
                .flatten();
            hits.push(SearchHit {
                room_id: room.room_id().to_string(),
                event_id: message.event_id.to_string(),
                sender: message.sender.to_string(),
                sender_name: member.and_then(|m| m.display_name().map(ToOwned::to_owned)),
                is_own: self.client.user_id() == Some(&message.sender),
                body: message.body,
                timestamp_ms: message.timestamp_ms,
            });
        }
        Ok(hits)
    }

    /// Die Ereignisse eines Raums, die auf diesem Geraet liegen, entschluesselt.
    pub(super) async fn stored_events(
        &self,
        room: &Room,
    ) -> Result<Vec<Raw<AnySyncTimelineEvent>>, CoreError> {
        let state = self
            .client
            .event_cache_store()
            .lock()
            .await
            .map_err(CoreError::other)?;
        let store = match state {
            EventCacheStoreLockState::Clean(store) | EventCacheStoreLockState::Dirty(store) => {
                store
            }
        };
        let events = store
            .get_room_events(room.room_id(), None, None)
            .await
            .map_err(CoreError::other)?;
        Ok(events.iter().map(|event| event.raw().clone()).collect())
    }

    async fn stored_messages(&self, room: &Room) -> Result<Vec<Stored>, CoreError> {
        let events = self.stored_events(room).await?;
        let (lifetime, now) = (vanish::lifetime(room), vanish::now_ms());
        Ok(events
            .iter()
            .filter_map(|raw| {
                let mut stored = to_stored(raw.deserialize().ok()?)?;
                let payment = payment::short_text(raw);
                if payment.is_none() && vanish::expired(stored.timestamp_ms, lifetime, now) {
                    return None;
                }
                let text = payment
                    .or_else(|| meeting::short_text(raw))
                    .or_else(|| helpers::short_text(raw))
                    .or_else(|| together::short_text(raw));
                if let Some(text) = text {
                    stored.body = text;
                }
                Some(stored)
            })
            .collect())
    }
}

fn to_stored(event: AnySyncTimelineEvent) -> Option<Stored> {
    let AnySyncTimelineEvent::MessageLike(AnySyncMessageLikeEvent::RoomMessage(
        SyncMessageLikeEvent::Original(event),
    )) = event
    else {
        return None;
    };
    let (content, replaces) = match event.content.relates_to {
        Some(Relation::Replacement(edit)) => (edit.new_content.msgtype, Some(edit.event_id)),
        _ => (event.content.msgtype, None),
    };
    Some(Stored {
        event_id: event.event_id,
        sender: event.sender,
        timestamp_ms: event.origin_server_ts.0.into(),
        body: searchable(&content),
        replaces,
    })
}

/// Text der Nachricht, bei Anhaengen Dateiname und Bildunterschrift.
fn searchable(content: &MessageType) -> String {
    let (name, caption) = match content {
        MessageType::Image(c) => (c.filename(), c.caption()),
        MessageType::File(c) => (c.filename(), c.caption()),
        MessageType::Video(c) => (c.filename(), c.caption()),
        MessageType::Audio(c) => (c.filename(), c.caption()),
        other => return other.body().to_owned(),
    };
    match caption {
        Some(caption) => format!("{caption} ({name})"),
        None => name.to_owned(),
    }
}

/// Setzt Bearbeitungen ein: Es zaehlt nur die letzte Fassung, und nur, wenn sie
/// vom selben Absender stammt. Geloeschte Nachrichten fehlen samt Fassungen.
fn latest_versions(stored: Vec<Stored>) -> Vec<Stored> {
    let mut edits: HashMap<OwnedEventId, Vec<Stored>> = HashMap::new();
    let mut messages = Vec::new();
    for message in stored {
        match &message.replaces {
            Some(original) => edits.entry(original.clone()).or_default().push(message),
            None => messages.push(message),
        }
    }
    for message in &mut messages {
        let latest = edits
            .remove(&message.event_id)
            .into_iter()
            .flatten()
            .filter(|e| e.sender == message.sender)
            .max_by_key(|e| e.timestamp_ms);
        if let Some(edit) = latest {
            message.body = edit.body;
        }
    }
    messages
}

fn words(query: &str) -> Vec<String> {
    query
        .to_lowercase()
        .split_whitespace()
        .map(ToOwned::to_owned)
        .collect()
}

fn matches(body: &str, words: &[String]) -> bool {
    let body = body.to_lowercase();
    words.iter().all(|word| body.contains(word))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn stored(id: &str, sender: &str, at: u64, body: &str, replaces: Option<&str>) -> Stored {
        let event_id = |id: &str| OwnedEventId::try_from(format!("${id}:matrix.test")).unwrap();
        Stored {
            event_id: event_id(id),
            sender: OwnedUserId::try_from(format!("@{sender}:matrix.test")).unwrap(),
            timestamp_ms: at,
            body: body.to_owned(),
            replaces: replaces.map(event_id),
        }
    }

    #[test]
    fn alle_woerter_muessen_vorkommen() {
        let words = words("  Acht TRAINING ");
        assert!(matches("Training um acht", &words));
        assert!(!matches("Training um neun", &words));
        assert!(matches("Schöne GRÜSSE", &super::words("grüsse schöne")));
    }

    #[test]
    fn nur_die_letzte_eigene_fassung_zaehlt() {
        let result = latest_versions(vec![
            stored("a", "anna", 1, "um acht", None),
            stored("c", "anna", 3, "um zehn", Some("a")),
            stored("b", "anna", 2, "um neun", Some("a")),
            stored("d", "bert", 4, "gefälscht", Some("a")),
            stored("e", "anna", 5, "Original fehlt", Some("x")),
        ]);
        let bodies: Vec<_> = result.iter().map(|m| m.body.as_str()).collect();
        assert_eq!(bodies, ["um zehn"]);
    }
}
