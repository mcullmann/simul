//! Karten, die noch in der Sende-Warteschlange stehen. Die Zeitleiste des SDK
//! kennt von ihnen nur, was sie selbst versteht, nicht den ganzen Inhalt. Ohne
//! ihn saehe man ohne Netz nichts von dem, was man gerade eingetragen hat.

use std::{
    collections::{HashMap, HashSet},
    sync::Arc,
};

use matrix_sdk::{
    ruma::{events::AnySyncTimelineEvent, serde::Raw, OwnedTransactionId, TransactionId},
    send_queue::{LocalEcho, LocalEchoContent, RoomSendQueueUpdate, SendHandle},
    store::SerializableEventContent,
    Room,
};
use matrix_sdk_ui::{eyeball_im::Vector, timeline::TimelineItem};
use serde_json::json;
use tokio::sync::broadcast::{error::TryRecvError, Receiver};

pub(super) type Event = Raw<AnySyncTimelineEvent>;

/// Der Inhalt eigener Ereignisse, bis der Server sie zurueckschickt.
pub(super) struct Unsent {
    room: Room,
    updates: Option<Receiver<RoomSendQueueUpdate>>,
    contents: HashMap<OwnedTransactionId, Content>,
}

struct Content {
    event: Event,
    /// Stand schon in der Zeitleiste. Fehlt es dort wieder, ist es erledigt.
    shown: bool,
}

impl Unsent {
    /// Nur fuer Raeume von Bereichen. Anderswo bleibt es leer.
    pub(super) async fn of(room: &Room) -> Self {
        let mut unsent = Self {
            room: room.clone(),
            updates: None,
            contents: HashMap::new(),
        };
        unsent.load().await;
        unsent
    }

    async fn load(&mut self) {
        if super::area::area_of(&self.room).is_none() {
            return;
        }
        let Ok((waiting, updates)) = self.room.send_queue().subscribe().await else {
            return;
        };
        self.updates = Some(updates);
        for echo in waiting {
            self.add(echo);
        }
    }

    fn add(&mut self, echo: LocalEcho) {
        if let LocalEchoContent::Event {
            serialized_event, ..
        } = echo.content
        {
            self.put(echo.transaction_id, &serialized_event);
        }
    }

    fn put(&mut self, id: OwnedTransactionId, content: &SerializableEventContent) {
        let (content, kind) = content.raw();
        if let Ok(event) = Raw::new(&json!({ "type": kind, "content": content })) {
            let shown = self.contents.get(&id).is_some_and(|old| old.shown);
            let event = event.cast_unchecked();
            self.contents.insert(id, Content { event, shown });
        }
    }

    /// Holt nach, was sich geaendert hat. Erst die Eintraege lesen, dann das
    /// hier: Die Warteschlange meldet Neues, bevor es in der Zeitleiste steht.
    pub(super) async fn catch_up(&mut self, items: &Vector<Arc<TimelineItem>>) {
        // Ein eben angelegter Raum kennt seinen Typ erst nach dem Abgleich.
        if self.updates.is_none() {
            self.load().await;
        }
        while let Some(updates) = &mut self.updates {
            match updates.try_recv() {
                Ok(RoomSendQueueUpdate::NewLocalEvent(echo)) => self.add(echo),
                Ok(RoomSendQueueUpdate::ReplacedLocalEvent {
                    transaction_id,
                    new_content,
                }) => self.put(transaction_id, &new_content),
                Ok(_) => {}
                Err(TryRecvError::Lagged(_)) => self.load().await,
                Err(TryRecvError::Empty | TryRecvError::Closed) => break,
            }
        }
        if self.contents.is_empty() {
            return;
        }
        let shown: HashSet<&TransactionId> = items
            .iter()
            .filter_map(|item| item.as_event()?.transaction_id())
            .collect();
        self.contents.retain(|id, content| {
            let now = shown.contains(&**id);
            let before = std::mem::replace(&mut content.shown, now);
            now || !before
        });
    }

    pub(super) fn get(&self, id: &TransactionId) -> Option<&Event> {
        Some(&self.contents.get(id)?.event)
    }
}

/// Womit sich eine noch nicht gesendete Nachricht aendern laesst.
pub(super) async fn handle(room: &Room, id: &TransactionId) -> Option<SendHandle> {
    let (waiting, _) = room.send_queue().subscribe().await.ok()?;
    waiting.into_iter().find_map(|echo| match echo.content {
        LocalEchoContent::Event { send_handle, .. } if echo.transaction_id == id => {
            Some(send_handle)
        }
        _ => None,
    })
}
